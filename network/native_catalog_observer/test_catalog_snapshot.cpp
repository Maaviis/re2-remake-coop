// Same translation unit exercises the private wrapper helpers without loading RE2.
#include "catalog_observer.cpp"
#include <cstdlib>
#include <iostream>
#include <sstream>
#include <thread>
void check(bool value,const char* reason) {if(!value){std::cerr<<reason<<'\n';std::exit(1);}}
int main(int argc,char** argv) {
 check(argc==2,"fixture output directory missing");
 directory=std::filesystem::path(argv[1]);
 run_id="00000000000000000000000000000000";status="fixture";
 check(same_path(L"C:/Steam/steamclient64.dll",L"c:/steam/steamclient64.dll"),"Windows path comparison failed");
 check(!same_path(L"C:/Steam/steamclient64.dll",L"C:/other/steamclient64.dll"),"foreign module path accepted");
 check(!owned(reinterpret_cast<void*>(&publish),GetModuleHandleW(L"kernel32.dll")),"foreign pointer owner accepted");
 check(!readable(reinterpret_cast<void*>(std::uintptr_t{1}),sizeof(void*)),"unreadable context accepted");
 check(std::string(label(0))=="data00-1"&&std::string(label(1))=="data000"
  &&std::string(label(22))=="slot021"&&std::string(label(999))=="unknown","sanitized target labels incorrect");
 check(publish(),"snapshot publication failed");
 std::ifstream input(directory/L"re2_coop_catalog_reads.json",std::ios::binary);
 std::stringstream data;data<<input.rdbuf();const auto text=data.str();input.close();
 for(const auto* required:{"\"schema\":1","\"source\":\"steam_catalog_observer\"","\"reason\":\"fixture\"",
  "\"digests_enabled\":false","\"reads\":{","\"metadata\":{","\"event_sequence\":0","\"active\":false"})
  check(text.find(required)!=std::string::npos,"snapshot contract missing");
 for(std::size_t n=0;n<coop::known_read_targets;++n)
  check(text.find(coop::known_read_target(n))==std::string::npos,"raw path exported");
 for(const auto* forbidden:{"\"handle\":","\"SteamID\":","\"buffer\":","\"address\":"})
  check(text.find(forbidden)==std::string::npos,"private native identity exported");
 check(!std::filesystem::exists(directory/L"re2_coop_catalog_reads.json.tmp"),"temporary snapshot retained");
 check(!reads.table()&&!metadata.table(),"serialization attached a native hook");
 guard_run_id="11111111111111111111111111111111";
 check(receipt_field("{\"active\":false,\"nested\":{\"active\":true}}","active")=="false","nested receipt key overrode top level");
 check(receipt_field("{\"active\":true,\"active\":false}","active").empty(),"duplicate top-level receipt key accepted");
 check(receipt_field("{\"nested\":{\"active\":true}}","active").empty(),"nested receipt key accepted");
 // Receipt gate: same PID, exact build and recent completed guard required.
 check(!completed_guard_receipt(),"absent guard completion receipt accepted");
 const auto receipt=directory/L"re2_coop_native_save_guard.json";
 const auto write_receipt=[&](std::uint32_t pid,std::time_t at) {
  std::ofstream out(receipt,std::ios::binary|std::ios::trunc);
  out<<"{\"schema\":1,\"source\":\"steam_storage_guard\",\"active\":true,\"reason\":\"ok\",\"interface\":\"014\","
   <<"\"run_id\":\""<<guard_run_id<<"\",\"game_pid\":"<<pid<<",\"app_id\":883710,\"build_id\":11636119,\"guarded_methods\":10,\"at\":"<<at<<'}';
 };
 write_receipt(GetCurrentProcessId(),std::time(nullptr));check(completed_guard_receipt(),"fresh guard completion receipt rejected");
 write_receipt(GetCurrentProcessId()+1,std::time(nullptr));check(!completed_guard_receipt(),"foreign PID guard receipt accepted");
 write_receipt(GetCurrentProcessId(),std::time(nullptr)-60);check(!completed_guard_receipt(),"stale guard receipt accepted");
 std::filesystem::remove(receipt);
 // Ownership policy fixture only: marker predicates do not impersonate any
 // real Steam/guard module and do not establish live DLL coexistence.
 auto* steam_marker=reinterpret_cast<void*>(&publish);
 auto* guard_marker=reinterpret_cast<void*>(&tick);
 auto* foreign_marker=reinterpret_cast<void*>(&label);
 std::array<void*,coop::metadata_prefix_size> table{};table.fill(steam_marker);
 const auto steam_owner=[&](void* entry){return entry==steam_marker;};
 const auto guard_owner=[&](void* entry){return entry==guard_marker;};
 check(!eligible_table(table.data(),steam_owner,guard_owner),"unguarded writer table accepted");
 for(const auto slot:writer_slots)table[slot]=guard_marker;
 const auto guarded=table;
 check(eligible_table(table.data(),steam_owner,guard_owner),"guard-first policy table rejected");
 check(table==guarded,"ownership gate modified writers");
 table[1]=foreign_marker;
 check(!eligible_table(table.data(),steam_owner,guard_owner),"foreign read entry accepted");table=guarded;
 table[19]=foreign_marker;
 check(!eligible_table(table.data(),steam_owner,guard_owner),"foreign metadata entry accepted");table=guarded;
 for(std::size_t n=0;n<writer_slots.size();++n)guarded_writers[n]=table[writer_slots[n]];
 check(writer_gate_intact(table.data(),guard_owner),"captured writer gate failed");
 table[0]=foreign_marker;
 check(!writer_gate_intact(table.data(),guard_owner),"changed writer owner accepted");table=guarded;
 check(table==guarded,"writer ownership fixture mutation escaped reset");
 const auto file=directory/L"re2_coop_catalog_reads.json";
 // An external receipt reader can briefly deny Windows replacement. Keep the
 // old complete snapshot and publish once after that bounded reader closes.
 const auto transient=CreateFileW(file.c_str(),GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);
 check(transient!=INVALID_HANDLE_VALUE,"transient receipt reader failed");
 const auto before_transient=sample;
 std::thread reader([transient]{Sleep(8);CloseHandle(transient);});
 const bool published_after_reader=publish();reader.join();
 check(published_after_reader&&sample==before_transient+1,"brief receipt reader retired publication");
 // A failed atomic replace must never advance receipt freshness.
 const auto before=sample;
 const auto locked=CreateFileW(file.c_str(),GENERIC_READ,0,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);
 check(locked!=INVALID_HANDLE_VALUE,"publication failure fixture lock failed");
 check(!publish()&&sample==before,"failed publication advanced sample");
 SetEnvironmentVariableA("RE2_COOP_CATALOG_READ_OBSERVER",nullptr);
 tick();check(retired&&std::string(status)=="publication_failed"&&sample==before&&publication_failures==1,
  "publication failure failed to retire without advancing freshness");
 CloseHandle(locked);
 SetEnvironmentVariableA("RE2_COOP_CATALOG_READ_OBSERVER",nullptr);
 tick();const auto after=sample;tick();
 check(after==before+1&&sample==after,"publication throttle failed");
 check(!reads.table()&&!metadata.table(),"disabled fixture attached hooks");
 std::cout<<"Wrapper ownership helpers and sanitized atomic snapshot contract verified\n";
}
