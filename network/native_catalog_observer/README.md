# Passive catalog observer (isolated diagnosis only)

`re2_coop_catalog_observer.dll` forwards the original Steam RemoteStorage014
read methods (slots 1, 3, 4) and metadata methods (slots 13–22). It does not
instantiate StorageGuard, call a writer, supply/replay bytes, manufacture native
callbacks/results, select a save, or load a game. The existing guard DLL stays
separate. Buffer fingerprinting is compiled from the pinned source but disabled.

## Required launch contract

Use only the parent supervisor's isolated, process-exit-bounded diagnostic run.
The supervisor installs only the pinned write guard plus this observer, creates
save protection before process creation, and sets both:

- `RE2_COOP_CATALOG_READ_OBSERVER=1`
- `RE2_COOP_SAVE_GUARD_RUN_ID` to exactly 32 lowercase hexadecimal characters.

The observer rejects any executable basename except `re2.exe`, independently
verifies App 883710/build 11636119/storage014, expected Steam module paths and
executable original method ownership, and binds the Steam user/interface context.
Before attachment it requires the exact loaded executable-relative
`reframework/plugins/re2_coop_steam_save_guard.dll` to own every writer slot
0, 2, 5–12, and a completed schema-1 active guard receipt, at most two seconds old,
with matching PID/app/build/interface and inherited guard run ID. The bounded
receipt reader uses unique top-level fields from the guard-generated JSON; it is
not a general JSON validator or a defense against malicious in-process writers.
The supervisor must ensure the receipt comes from the intended guard.

Only serialized REFramework UpdateBehavior callbacks expose hooks; initialization
pins this observer module until process exit and registers the callback first.
Guard initialization/attachment must not run concurrently on another thread.
Only the observed original entries are saved and trusted as Steam delegates.
Writer entries are never changed and must remain the exact guard-owned entries.
Every UpdateBehavior verifies integrity even when publication is throttled.
Any loss permanently retires observation and attempts owned-entry restoration.
The reused core detach is best effort: `residual_hooks_possible` reports retained
table state, but cannot prove that every page protection restoration succeeded.
End the isolated process after diagnosis; do not unload/reinitialize plugins.

## Report contract

`reframework/data/re2_coop_catalog_reads.json` is separate from guard output.
Schema 1 includes source `steam_catalog_observer`, game PID, independent observer
run ID, guard run ID, app/build/interface, active/reason, wall-clock `at`,
monotonic `tick_ms`, and a monotonically increasing `sample`.
`reads` contains bounded request/completion events and per-target accounting;
`metadata` contains bounded method events, counters, and per-target accounting.
Their event sequences are independent, not a merged total order.
Read-call counter order is slots 1/3/4. Metadata-call order is slots 13–22.
Labels are `data00-1`, `data000`, `slot001` through `slot021`, `unknown`, `global`.
Only these symbolic labels are exported, with sizes/ranges/counts and results;
no native handles, addresses, Steam IDs, raw paths, buffers, or digests are exported.

Ordinary publication occurs at most every 200 ms; status changes publish
immediately. Atomic replacement has no WRITE_THROUGH. `sample` advances only
after successful replacement. A write/rename failure retires the observer, logs
the failure, deletes a stale receipt when possible, and tries to publish an
inactive receipt immediately. `publication_ok`, `publication_failures`, and
`residual_hooks_possible` describe the successfully published snapshot. A locked
old file may resist deletion/replacement: consumers must require increasing
sample/tick, bind PID/run IDs, and enforce a TTL. Never trust active=true alone.

## Build and E2 checks

Configure this standalone CMake directory for Windows x64 with
`REFRAMEWORK_INCLUDE_DIR` pointing to a directory containing `reframework/API.h`.
The locally reused SDK header matches official REFramework commit
`d1461375aee4ec3f313170f8eaad12064eb542d9` after CRLF normalization.
Use MSVC Release; the targets enable `/W4 /WX`. With this workstation's VS tools:

```powershell
$cmake = 'C:/Program Files/Microsoft Visual Studio/2022/Community/Common7/IDE/CommonExtensions/Microsoft/CMake/CMake/bin/cmake.exe'
$ctest = 'C:/Program Files/Microsoft Visual Studio/2022/Community/Common7/IDE/CommonExtensions/Microsoft/CMake/CMake/bin/ctest.exe'
& $cmake --build network/native_catalog_observer/build --config Release -- /m:1 /nr:false
& $ctest --test-dir network/native_catalog_observer/build -C Release --output-on-failure
```

The five tests cover read/metadata ABI and original results/outputs/error states,
size bounds, conservative read correlation, bounded concurrent ledgers,
owned-entry detach, unchanged original writers, buffer helper vectors, receipt
field selection/freshness/PID, serialization privacy, throttling and publication
failure retirement/recovery. Atomic replacement tolerates a brief external
reader through at most 20 attempts, 5 ms requested waits and a 100 ms elapsed
cutoff, only for Windows errors 5/32/33. This can briefly stall the diagnostic
update callback under contention. Persistent failure still retires observation
without advancing sample freshness. A real Windows file-reader fixture failed
before this correction and passes with it; the permanent lock fixture remains.
The ownership-policy fixture uses explicit marker
predicates; it does not load or impersonate the actual guard and does not prove
live guard/observer coexistence. Digest tests test the reused optional helper,
not enabled runtime behavior. No test starts the actual game.

`PROVENANCE.json` records pinned PR128 source commit/blob IDs. Eleven reused
files are byte-identical; two fixtures are declared adaptations removing their
StorageGuard instantiation and asserting unchanged original writer forwarding.

## Remaining evidence gap

Fixtures remain E2. The [isolated E3 record](../../validation/native-catalog-coexistence-e3-2026-11-29.json)
establishes guard/observer coexistence, 13 successful startup read completions
with no retained pending tickets in the full-current-profile control, 1-percent
audio readback and verified original-profile/cache recovery. The native title
had no qualified open state observed in that control, so the existing preflight timed out
without issuing a catalog refresh or load. The cause of that title state is not
established. No result yet identifies the reads caused by one controlled
`SaveService.updateSaveFileDetailTbl(0)` or proves guest Continue. Native
Host-local/Guest Continue needs its own later proof; no guest byte provider is
supplied by this observer.
