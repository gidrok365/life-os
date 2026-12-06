// Linux-only test shim: Ubuntu's libsqlite3 is built without SQLITE_ENABLE_SNAPSHOT,
// GRDB references these symbols. Never compiled for iOS.
#include "stub.h"
int sqlite3_snapshot_get(void *db, const char *s, void **p) { return 1; }
int sqlite3_snapshot_open(void *db, const char *s, void *p) { return 1; }
int sqlite3_snapshot_recover(void *db, const char *s) { return 1; }
int sqlite3_snapshot_cmp(void *a, void *b) { return 0; }
void sqlite3_snapshot_free(void *p) {}
