/* Fleet policy (SPEC 6.2 item 15): leak detection off at build time; ASan stays on. */
int __lsan_is_turned_off() { return 1; }
