#include <windows.h>
#include <bcrypt.h>
#include <reframework/API.h>
#include "storage_reads.h"
#include "storage_metadata.h"
#include <filesystem>
#include <fstream>
#include <mutex>
#include <string>
#include <ctime>
#include <charconv>

namespace {
coop::StorageReadObserver reads;
coop::StorageMetadataObserver metadata;
std::mutex control;
std::filesystem::path directory, executable_directory;
std::string run_id,guard_run_id;
void* context{};
std::array<void*, coop::metadata_prefix_size> originals{};
bool retired{};
HMODULE attached_api{},attached_client{},attached_guard{};
int attached_user{};
void* attached_utility{};
void* attached_application{};
const REFrameworkPluginFunctions* framework{};
std::uint64_t last_publication_attempt{}, publication_failures{};
bool publication_attempted{};
constexpr std::uint64_t publication_interval_ms=200;
constexpr std::array<std::size_t,10> writer_slots{{0,2,5,6,7,8,9,10,11,12}};
std::array<void*,writer_slots.size()> guarded_writers{};
std::uint64_t sample{};
const char* status = "initializing";

bool readable(const void* pointer, std::size_t bytes) {
 MEMORY_BASIC_INFORMATION info{};
 if (!pointer || VirtualQuery(pointer,&info,sizeof(info))!=sizeof(info)
  || info.State!=MEM_COMMIT || (info.Protect&(PAGE_NOACCESS|PAGE_GUARD))) return false;
 const auto start=reinterpret_cast<std::uintptr_t>(pointer), base=reinterpret_cast<std::uintptr_t>(info.BaseAddress);
 return start>=base && bytes<=info.RegionSize && start-base<=info.RegionSize-bytes;
}
bool owned(const void* pointer, HMODULE expected) {
 HMODULE actual{}; MEMORY_BASIC_INFORMATION info{};
 if(!pointer||VirtualQuery(pointer,&info,sizeof(info))!=sizeof(info)||info.State!=MEM_COMMIT
  ||(info.Protect&(PAGE_NOACCESS|PAGE_GUARD))
  ||!(info.Protect&(PAGE_EXECUTE|PAGE_EXECUTE_READ|PAGE_EXECUTE_READWRITE|PAGE_EXECUTE_WRITECOPY)))return false;
 return expected && GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS
  |GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,reinterpret_cast<LPCWSTR>(pointer),&actual) && actual==expected;
}
std::filesystem::path module_path(HMODULE module) {
 wchar_t path[32768]{};
 const auto n=GetModuleFileNameW(module,path,static_cast<DWORD>(std::size(path)));
 return n && n<std::size(path) ? std::filesystem::path(path) : std::filesystem::path{};
}
bool same_path(const std::filesystem::path& a,const std::filesystem::path& b) {
 return !a.empty() && !b.empty() && _wcsicmp(a.lexically_normal().c_str(),b.lexically_normal().c_str())==0;
}
bool trusted_modules(HMODULE api,HMODULE client) {
 if(!api||!client||!same_path(module_path(api),executable_directory/L"steam_api64.dll")) return false;
 wchar_t root[32768]{}; DWORD size=sizeof(root);
 if(RegGetValueW(HKEY_CURRENT_USER,L"Software\\Valve\\Steam",L"SteamPath",RRF_RT_REG_SZ,
  nullptr,root,&size)!=ERROR_SUCCESS) return false;
 return same_path(module_path(client),std::filesystem::path(root)/L"steamclient64.dll");
}
template<class F> F resolve(HMODULE module,const char* name) {
 const auto address=GetProcAddress(module,name);
 if(!owned(reinterpret_cast<void*>(address),module)) return nullptr;
#pragma warning(suppress : 4191)
 return reinterpret_cast<F>(address);
}
bool enabled() {
 char flag[3]{};
 return GetEnvironmentVariableA("RE2_COOP_CATALOG_READ_OBSERVER",flag,sizeof(flag))==1 && flag[0]=='1';
}
std::string diagnostic_guard_token() {
 char token[33]{};
 if(GetEnvironmentVariableA("RE2_COOP_SAVE_GUARD_RUN_ID",token,sizeof(token))!=32)return {};
 for(std::size_t n=0;n<32;++n)if(!((token[n]>='0'&&token[n]<='9')||(token[n]>='a'&&token[n]<='f')))return {};
 return std::string(token,32);
}
void detach() { metadata.detach(); reads.detach(); retired=true; }
bool observed_slot(std::size_t slot,void*& replacement) {
 for(const auto& method:coop::storage_read_methods()) if(slot==method.slot) {replacement=method.replacement;return true;}
 for(const auto& method:coop::storage_metadata_methods()) if(slot==method.slot) {replacement=method.replacement;return true;}
 return false;
}
// Pure ownership policy, injectable only in this translation unit's fixture.
// It does not attach hooks, invoke writers, or claim a live guard proof.
template<class SteamOwner,class GuardOwner>
bool eligible_table(void* const* table,SteamOwner steam_owner,GuardOwner guard_owner) {
 for(const auto slot:writer_slots) if(!guard_owner(table[slot]))return false;
 for(std::size_t n=0;n<originals.size();++n) {
  void* replacement{};
  if(observed_slot(n,replacement)&&!steam_owner(table[n]))return false;
 }
 return true;
}
template<class GuardOwner>
bool writer_gate_intact(void* const* table,GuardOwner guard_owner) {
 for(std::size_t n=0;n<writer_slots.size();++n)
  if(table[writer_slots[n]]!=guarded_writers[n]||!guard_owner(table[writer_slots[n]]))return false;
 return true;
}
HMODULE trusted_guard_module() {
 const auto expected=executable_directory/L"reframework"/L"plugins"/L"re2_coop_steam_save_guard.dll";
 const auto module=GetModuleHandleW(expected.c_str());
 return module&&same_path(module_path(module),expected)?module:nullptr;
}
// Bounded top-level field scanner for the guard's generated compact JSON.
// Nested values and escaped strings are skipped; only unique top-level fields
// are considered. This is a receipt contract reader, not a general JSON parser.
std::string_view receipt_field(std::string_view text,std::string_view wanted) {
 std::size_t n=0;std::string_view found;bool duplicate=false;
 const auto space=[&]{while(n<text.size()&&(text[n]==' '||text[n]=='\n'||text[n]=='\r'||text[n]=='\t'))++n;};
 space();if(n==text.size()||text[n++]!='{')return {};
 for(;;) {
  space();if(n==text.size())return {};
  if(text[n]=='}'){++n;space();return n==text.size()&&!duplicate?found:std::string_view{};}
  if(text[n++]!='"')return {};
  const auto key_start=n;bool escaped=false;
  while(n<text.size()&&text[n]!='"'){if(text[n]=='\\'){escaped=true;if(++n==text.size())return {};}++n;}
  if(n==text.size())return {};
  const auto key=text.substr(key_start,n-key_start);++n;space();
  if(n==text.size()||text[n++]!=':')return {};
  space();const auto value_start=n;
  unsigned depth=0;bool quoted=false;
  for(;n<text.size();++n) {
   const auto c=text[n];
   if(quoted){if(c=='\\'){if(++n==text.size())return {};}else if(c=='"')quoted=false;continue;}
   if(c=='"'){quoted=true;continue;}
   if(c=='{'||c=='['){if(++depth>16)return {};continue;}
   if(c=='}'||c==']'){if(!depth)break;--depth;continue;}
   if(c==','&&!depth)break;
  }
  if(n==text.size()||quoted||depth||n==value_start)return {};
  auto value=text.substr(value_start,n-value_start);
  while(!value.empty()&&(value.back()==' '||value.back()=='\n'||value.back()=='\r'||value.back()=='\t'))value.remove_suffix(1);
  if(!escaped&&key==wanted){if(!found.empty())duplicate=true;found=value;}
  if(text[n]==','){++n;continue;}
  if(text[n]!='}')return {};
 }
}
bool completed_guard_receipt() {
 // Initial attachment only. Completion is exported after guard.attach restores
 // page protection; env-token startup excludes concurrent runtime attachment.
 std::ifstream input(directory/L"re2_coop_native_save_guard.json",std::ios::binary);
 if(!input)return false;
 std::string text(65537,'\0');input.read(text.data(),static_cast<std::streamsize>(text.size()));
 const auto count=input.gcount();if(count<=0||count>65536)return false;
 text.resize(static_cast<std::size_t>(count));
 const auto number=[&](const char* key,std::uint64_t expected) {
  const auto field=receipt_field(text,key);if(field.empty())return false;std::uint64_t value{};
  const auto parsed=std::from_chars(field.data(),field.data()+field.size(),value);
  return parsed.ec==std::errc{}&&parsed.ptr==field.data()+field.size()&&value==expected;
 };
 const auto now=std::time(nullptr);bool fresh=false;
 for(std::uint64_t age=0;age<=2;++age)if(now>=static_cast<std::time_t>(age)&&number("at",static_cast<std::uint64_t>(now)-age))fresh=true;
 return fresh&&receipt_field(text,"source")=="\"steam_storage_guard\""&&receipt_field(text,"active")=="true"
  &&receipt_field(text,"reason")=="\"ok\""&&receipt_field(text,"interface")=="\"014\""
  &&receipt_field(text,"run_id")==std::string("\"")+guard_run_id+"\""
  &&number("schema",1)&&number("game_pid",GetCurrentProcessId())&&number("app_id",883710)&&number("build_id",11636119)&&number("guarded_methods",10);
}
const char* refresh() {
 if(!enabled()) { if(context)detach(); return "disabled"; }
 if(retired)return status;
 if(guard_run_id.empty()||diagnostic_guard_token()!=guard_run_id)return "diagnostic_guard_token_missing_or_changed";
 const auto api=GetModuleHandleW(L"steam_api64.dll"),client=GetModuleHandleW(L"steamclient64.dll");
 if(!api||!client)return "waiting_for_steam";
 if(!trusted_modules(api,client))return "untrusted_steam_modules";
 const auto guard=trusted_guard_module();
 if(!guard)return "waiting_for_native_write_guard";
 using Get=void*(*)();using User=int(*)();using Find=void*(*)(int,const char*);
 using App=std::uint32_t(*)(void*);using Build=std::int32_t(*)(void*);
 const auto user=resolve<User>(api,"SteamAPI_GetHSteamUser");
 const auto storage=resolve<Get>(api,"SteamAPI_SteamRemoteStorage_v014");
 const auto find=resolve<Find>(api,"SteamInternal_FindOrCreateUserInterface");
 const auto utils=resolve<Get>(api,"SteamAPI_SteamUtils_v010");
 const auto apps=resolve<Get>(api,"SteamAPI_SteamApps_v008");
 const auto app=resolve<App>(api,"SteamAPI_ISteamUtils_GetAppID");
 const auto build=resolve<Build>(api,"SteamAPI_ISteamApps_GetAppBuildId");
 if(!user||!storage||!find||!utils||!apps||!app||!build)return "missing_steam_exports";
 const auto steam_user=user();
 auto* const utility=utils();auto* const application=apps();
 if(!steam_user||!utility||!application)return "waiting_for_steam_context";
 if(app(utility)!=883710||build(application)!=11636119)return "unsupported_game_build";
 auto* const current=storage();
 if(!current||current!=find(steam_user,"STEAMREMOTESTORAGE_INTERFACE_VERSION014"))return "storage_context_mismatch";
 if(!readable(current,sizeof(void*)))return "invalid_storage_context";
 auto** const table=*reinterpret_cast<void***>(current);
 if(!readable(table,sizeof(void*)*originals.size()))return "invalid_storage_table";
 if(context) {
  if(api!=attached_api||client!=attached_client||guard!=attached_guard||steam_user!=attached_user
   ||utility!=attached_utility||application!=attached_application)return "steam_context_changed";
  if(!writer_gate_intact(table,[&](void* entry){return owned(entry,guard);}))return "native_write_guard_changed";
  if(current!=context||table!=reads.table()||table!=metadata.table()||!reads.intact()||!metadata.intact())return "observer_integrity_lost";
  for(std::size_t n=0;n<originals.size();++n) {
   void* replacement{};
   if(observed_slot(n,replacement)&&(table[n]!=replacement||(!owned(originals[n],client)&&!owned(originals[n],api))))
    return "original_observed_table_changed";
  }
  return "ok";
 }
 if(!completed_guard_receipt())return "waiting_for_completed_native_write_guard";
 // Guard-first is mandatory: its validation requires original read slots.
 // Observe only Steam-owned reads/metadata after all ten writers are guarded.
 if(!eligible_table(table,[&](void* entry){return owned(entry,client)||owned(entry,api);},
  [&](void* entry){return owned(entry,guard);}))return "waiting_for_guarded_original_read_table";
 for(std::size_t n=0;n<originals.size();++n) {
  void* replacement{};if(observed_slot(n,replacement))originals[n]=table[n];
 }
 for(std::size_t n=0;n<writer_slots.size();++n)guarded_writers[n]=table[writer_slots[n]];
 if(!coop::configure_storage_buffer_digests(false))return "digest_configuration_failed";
 attached_api=api;attached_client=client;attached_guard=guard;attached_user=steam_user;
 attached_utility=utility;attached_application=application;
 context=current;
 if(!reads.attach(current)) {detach();return "read_attach_failed";}
 if(!metadata.attach(current)) {detach();return "metadata_attach_failed";}
 return "ok";
}
const char* label(std::size_t target) {
 // Export symbolic labels only, never native arguments or raw file paths.
 static constexpr const char* names[]={"data00-1","data000","slot001","slot002","slot003","slot004","slot005",
 "slot006","slot007","slot008","slot009","slot010","slot011","slot012","slot013","slot014","slot015",
 "slot016","slot017","slot018","slot019","slot020","slot021","unknown","global"};
 static_assert(std::size(names)==coop::metadata_target_count);
 return names[target< std::size(names)?target:coop::unknown_read_target];
}
bool publish() noexcept {
 try {
 const auto read=coop::storage_read_observation(); const auto meta=coop::storage_metadata_observation();
 std::filesystem::create_directories(directory);
 const auto temp=directory/L"re2_coop_catalog_reads.json.tmp",target=directory/L"re2_coop_catalog_reads.json";
 {
  std::ofstream f(temp,std::ios::binary|std::ios::trunc);
  f<<"{\"schema\":1,\"source\":\"steam_catalog_observer\",\"game_pid\":"<<GetCurrentProcessId()
   <<",\"run_id\":\""<<run_id<<"\",\"guard_run_id\":\""<<guard_run_id<<"\",\"at\":"<<std::time(nullptr)<<",\"sample\":"<<(sample+1)
   <<",\"tick_ms\":"<<GetTickCount64()<<",\"app_id\":883710,\"build_id\":11636119,\"interface\":\"014\",\"active\":"
   <<(std::string(status)=="ok"?"true":"false")<<",\"reason\":\""<<status
   <<"\",\"publication_ok\":true,\"publication_failures\":"<<publication_failures
   <<",\"residual_hooks_possible\":"<<((retired&&(reads.table()||metadata.table()))?"true":"false")
   <<",\"digests_enabled\":false,\"read_calls\":[";
  for(std::size_t n=0;n<read.calls.size();++n){if(n)f<<',';f<<read.calls[n];}
  f<<"],\"classification_errors\":"<<read.classification_errors<<",\"reads\":{\"available\":"<<(read.trace.available?"true":"false")
   <<",\"event_sequence\":"<<read.trace.event_sequence<<",\"discarded_events\":"<<read.trace.discarded_events
   <<",\"pending\":"<<read.trace.pending<<",\"retained_keys\":"<<read.trace.retained_keys
   <<",\"ambiguous_pending\":"<<read.trace.ambiguous_pending<<",\"collisions\":"<<read.trace.collisions
   <<",\"overflows\":"<<read.trace.overflows<<",\"unmatched_completions\":"<<read.trace.unmatched_completions
   <<",\"ambiguous_completions\":"<<read.trace.ambiguous_completions<<",\"bookkeeping_errors\":"<<read.trace.bookkeeping_errors<<",\"targets\":[";
  for(std::size_t n=0;n<read.trace.targets.size();++n) {
   if(n)f<<',';const auto& t=read.trace.targets[n];
   f<<"{\"target\":\""<<label(n)<<"\",\"sync_calls\":"<<t.sync_calls<<",\"sync_reported_bytes\":"<<t.sync_reported_bytes
    <<",\"async_requests\":"<<t.async_requests<<",\"invalid_handles\":"<<t.invalid_handles<<",\"requested_bytes\":"<<t.requested_bytes
    <<",\"completion_attempts\":"<<t.completion_attempts<<",\"completion_successes\":"<<t.completion_successes
    <<",\"completion_failures\":"<<t.completion_failures<<",\"successful_completion_bytes\":"<<t.successful_completion_bytes
    <<",\"oversized_completions\":"<<t.oversized_completions<<'}';
  }
  f<<"],\"events\":[";
  for(std::size_t n=0;n<read.trace.event_count;++n) {
   if(n)f<<',';const auto& e=read.trace.events[n];
   f<<"{\"sequence\":"<<e.sequence<<",\"request_id\":"<<e.request_id<<",\"target\":\""<<label(e.target)
    <<"\",\"phase\":\""<<coop::read_phase_name(e.phase)<<"\",\"offset\":"<<e.offset
    <<",\"requested_size\":"<<e.requested_size<<",\"completion_size\":"<<e.completion_size<<",\"result\":"<<(e.result?"true":"false")<<'}';
  }
  f<<"]},\"metadata\":{\"available\":"<<(meta.available?"true":"false")<<",\"event_sequence\":"<<meta.event_sequence
   <<",\"discarded_events\":"<<meta.discarded_events<<",\"observation_errors\":"<<meta.observation_errors
   <<",\"bookkeeping_errors\":"<<meta.bookkeeping_errors<<",\"calls\":[";
  for(std::size_t n=0;n<meta.calls.size();++n){if(n)f<<',';f<<meta.calls[n];}
  f<<"],\"targets\":[";
  for(std::size_t n=0;n<meta.targets.size();++n) {
   if(n)f<<','; f<<"{\"target\":\""<<label(n)<<"\",\"calls\":[";
   for(std::size_t m=0;m<meta.calls.size();++m){if(m)f<<',';f<<meta.targets[n][m];}f<<"]}";
  }
  f<<"],\"events\":[";
  for(std::size_t n=0;n<meta.event_count;++n) {
   if(n)f<<',';const auto& e=meta.events[n];
   f<<"{\"sequence\":"<<e.sequence<<",\"method\":\""<<coop::storage_metadata_methods()[e.method].name
    <<"\",\"target\":\""<<label(e.target)<<"\",\"index\":"<<e.index<<",\"name_returned\":"<<(e.name_returned?"true":"false");
   if(e.has_value)f<<",\"value\":"<<e.value;
   if(e.has_unsigned_value)f<<",\"unsigned_value\":"<<e.unsigned_value;
   if(e.has_secondary)f<<",\"secondary\":"<<e.secondary;
   f<<'}';
  }
  f<<"]}}";f.flush();if(!f)return false;
 }
 // Ordinary Windows JSON readers can briefly deny replacement, including on
 // systems where FILE_SHARE_DELETE still does not permit classic replacement.
 // Retry only expected contention errors; persistent failure still retires
 // the observer and must never advance the published sample.
 const auto replace_started=GetTickCount64();
 for(unsigned attempt=0;;++attempt) {
  if(MoveFileExW(temp.c_str(),target.c_str(),MOVEFILE_REPLACE_EXISTING))break;
  const auto error=GetLastError();
  if(attempt>=19||GetTickCount64()-replace_started>=100
     ||(error!=ERROR_ACCESS_DENIED&&error!=ERROR_SHARING_VIOLATION&&error!=ERROR_LOCK_VIOLATION))return false;
  Sleep(5);
 }
 ++sample;return true;
 } catch(...) {return false;}
}
void tick() {
 const std::lock_guard<std::mutex> lock(control);
 const auto previous=status;
 try {
  status=refresh();
  if(context&&std::string(status)!="ok"&&!retired)detach();
 } catch(...) {detach();status="observation_failed";}
 const auto now=GetTickCount64();
 if(publication_attempted&&std::string(previous)==status&&now-last_publication_attempt<publication_interval_ms)return;
 publication_attempted=true;last_publication_attempt=now;
 if(publish())return;
 ++publication_failures;detach();status="publication_failed";
 // Do not leave a previous active receipt as evidence if replacement failed.
 // A locked file may resist deletion too; consumers must require increasing
 // sample/tick and a TTL. Never advance sample for a failed publication.
 DeleteFileW((directory/L"re2_coop_catalog_reads.json").c_str());
 if(framework&&publication_failures==1)framework->log_error("RE2_COOP_CATALOG_OBSERVER publication_failed; retired, stale receipt invalid");
 // Attempt a fresh inactive receipt immediately; subsequent retries are bounded.
 publish();
}

}
extern "C" __declspec(dllexport) void reframework_plugin_required_version(REFrameworkPluginVersion* version) {
 *version={REFRAMEWORK_PLUGIN_VERSION_MAJOR,REFRAMEWORK_PLUGIN_VERSION_MINOR,REFRAMEWORK_PLUGIN_VERSION_PATCH,nullptr};
}
extern "C" __declspec(dllexport) bool reframework_plugin_initialize(const REFrameworkPluginInitializeParam* param) {
 if(!param||!param->functions)return false;
 const auto executable=module_path(nullptr);
 if(executable.empty()||_wcsicmp(executable.filename().c_str(),L"re2.exe")!=0)return false;
 if(!enabled())return true; // No hook, report, or callback without explicit opt-in.
 guard_run_id=diagnostic_guard_token();if(guard_run_id.empty())return false;
 executable_directory=executable.parent_path();directory=executable_directory/L"reframework"/L"data";
 unsigned char random[16]{};
 if(BCryptGenRandom(nullptr,random,sizeof(random),BCRYPT_USE_SYSTEM_PREFERRED_RNG)!=0)return false;
 constexpr char hex[]="0123456789abcdef";
 for(const auto byte:random){run_id+=hex[byte>>4];run_id+=hex[byte&15];}
 // A registered callback and cached forwarding delegates can outlive detach.
 // Keep code loaded until process exit, even if registration later fails.
 HMODULE pinned{};
 if(!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_PIN|GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS,
  reinterpret_cast<LPCWSTR>(&tick),&pinned))return false;
 framework=param->functions;
 if(!framework->on_pre_application_entry("UpdateBehavior",tick))return false;
 // Hooks are exposed only from the serialized engine callback, after the
 // independently initialized native guard has published completion evidence.
 return true;
}
