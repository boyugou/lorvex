# Sourced by the local and hosted Swift checks after building the test bundle.
# Pointer and field editor tests need an uncontested AppKit responder chain. The signal tests
# change process-wide write delivery, which can drain another test's changed
# tables before it reads them. Run these suites alone, then exclude exactly
# that set from the parallel pass.
run_full_swift_suites() {
  local isolated='CalendarAllDayInteractionTests|MacQuickAddTests|DetachedWindowConvergenceTests|LorvexCoreServiceTests[.]DatabaseChangeSignalTests'
  swift test --skip-build --no-parallel --filter "$isolated"
  swift test "$@" --skip "$isolated"
}
