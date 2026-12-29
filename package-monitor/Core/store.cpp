#include <sqlite3.h>
#include <string>
#include <memory>

struct History {
    sqlite3 *db=nullptr;
    sqlite3_stmt *put=nullptr;
    ~History(){sqlite3_finalize(put);sqlite3_close(db);}
    bool exec(const char *query) {
        return sqlite3_exec(db,query,nullptr,nullptr,nullptr)==SQLITE_OK;
    }
};

extern "C" History *db_open(const char *path) {
    auto h=std::make_unique<History>();
    if(sqlite3_open_v2(path,&h->db,SQLITE_OPEN_READWRITE|SQLITE_OPEN_CREATE|SQLITE_OPEN_NOFOLLOW,nullptr))return nullptr;
    sqlite3_busy_timeout(h->db,3000);
    sqlite3_limit(h->db,SQLITE_LIMIT_LENGTH,32<<20);
    if(!h->exec(R"(
        PRAGMA trusted_schema=OFF;
        CREATE TABLE IF NOT EXISTS history(
            id INTEGER PRIMARY KEY, scope TEXT NOT NULL, name TEXT NOT NULL, version TEXT NOT NULL,
            identity TEXT NOT NULL, first_seen INTEGER NOT NULL, last_seen INTEGER NOT NULL, evidence TEXT NOT NULL);
        CREATE INDEX IF NOT EXISTS by_package ON history(scope,name,id);
        CREATE TABLE IF NOT EXISTS reports(id INTEGER PRIMARY KEY CHECK(id=1), report TEXT NOT NULL);
    )"))return nullptr;
    return h.release();
}
extern "C" void db_close(History *h){delete h;}
extern "C" const char *db_read(History *h, int mode) {
    const char *queries[]={
        "SELECT report FROM reports WHERE id=1",
        R"(SELECT json_group_array(json_object('scope',scope,'name',name,'version',version,'identity',json(identity),'at',first_seen))
             FROM (SELECT * FROM history ORDER BY id DESC LIMIT 50000))"
    };
    sqlite3_stmt *s=nullptr;
    if(sqlite3_prepare_v2(h->db,queries[mode],-1,&s,nullptr))return nullptr;
    int result=sqlite3_step(s);
    auto data=result==SQLITE_DONE ? sqlite3_mprintf("null"):
        result==SQLITE_ROW ? sqlite3_mprintf("%s",sqlite3_column_text(s,0)):nullptr;
    sqlite3_finalize(s);
    return data;
}
// Store one revision per change. Rechecks retain the original comparison and refresh evidence.
extern "C" bool db_begin(History *h) {
    return h->exec("BEGIN IMMEDIATE") && !sqlite3_prepare_v2(h->db,R"(
        INSERT INTO history(id,scope,name,version,identity,first_seen,last_seen,evidence)
        VALUES((SELECT id FROM history WHERE id=(SELECT max(id) FROM history WHERE scope=?1 AND name=?2)
                 AND version=?3 AND identity=?4), ?1, ?2, ?3, ?4, unixepoch(),unixepoch(),?5)
        ON CONFLICT(id) DO UPDATE SET last_seen=unixepoch(),evidence=excluded.evidence
    )",-1,&h->put,nullptr);
}
extern "C" bool db_store(History *h,const char **values) {
    auto s=h->put;
    sqlite3_reset(s);
    for(int i=0;i<5;i++)if(sqlite3_bind_text(s,i+1,values[i],-1,SQLITE_TRANSIENT))return false;
    return sqlite3_step(s)==SQLITE_DONE;
}
extern "C" bool db_finish(History *h,const char *json) {
    sqlite3_stmt *s=nullptr;
    if(sqlite3_prepare_v2(h->db,"INSERT OR REPLACE INTO reports VALUES(1,?)",-1,&s,nullptr))return false;
    bool ok=!sqlite3_bind_text(s,1,json,-1,SQLITE_TRANSIENT) && sqlite3_step(s)==SQLITE_DONE;
    sqlite3_finalize(s);
    return ok && h->exec("COMMIT");
}
