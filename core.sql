-- Empty database only. Apply foreign_keys on each runtime connection.
PRAGMA foreign_keys=ON;
BEGIN;
CREATE TABLE pack(
 id TEXT,rev INTEGER CHECK(typeof(rev)='integer' AND rev>0),digest TEXT NOT NULL,
 rights TEXT NOT NULL, PRIMARY KEY(id,rev)
) WITHOUT ROWID;
CREATE TABLE concept(id TEXT PRIMARY KEY NOT NULL,kind TEXT NOT NULL,label TEXT NOT NULL);
CREATE TABLE edge(
 a TEXT REFERENCES concept,b TEXT REFERENCES concept,kind TEXT,source TEXT NOT NULL,
 PRIMARY KEY(a,b,kind,source),CHECK(a<>b)
) WITHOUT ROWID;
-- a requires b. Cycles in semantic relations are permitted.
CREATE TRIGGER prerequisite_dag BEFORE INSERT ON edge WHEN NEW.kind='prerequisite'
BEGIN
 SELECT RAISE(ABORT,'prerequisite cycle') WHERE NEW.a IN (
   WITH RECURSIVE reachable(n) AS (
     SELECT NEW.b UNION
     SELECT edge.b FROM edge JOIN reachable ON edge.a=reachable.n WHERE kind='prerequisite'
   ) SELECT n FROM reachable
 );
END;
CREATE TRIGGER replace_edge BEFORE UPDATE ON edge
BEGIN SELECT RAISE(ABORT,'replace edge in one transaction'); END;
CREATE TABLE item(
 id TEXT,pack_id TEXT,rev INTEGER,concept_id TEXT NOT NULL REFERENCES concept,
 sense_id TEXT NOT NULL,register TEXT NOT NULL,family TEXT NOT NULL,body TEXT NOT NULL,
 PRIMARY KEY(id,pack_id,rev),FOREIGN KEY(pack_id,rev) REFERENCES pack
) WITHOUT ROWID;
CREATE TABLE session(
 id TEXT PRIMARY KEY NOT NULL,owner TEXT NOT NULL,plan TEXT NOT NULL,zone TEXT NOT NULL,
 cursor INTEGER NOT NULL CHECK(typeof(cursor)='integer' AND cursor>=0),
 state TEXT NOT NULL CHECK(state IN ('planned','active','paused','submitted','graded','completed','abandoned'))
);
CREATE TABLE event(
 id TEXT PRIMARY KEY NOT NULL,session_id TEXT NOT NULL REFERENCES session,
 item_id TEXT,pack_id TEXT,rev INTEGER,skill TEXT NOT NULL,direction TEXT NOT NULL,
 rubric_rev INTEGER NOT NULL CHECK(typeof(rubric_rev)='integer' AND rubric_rev>0),
 kind TEXT NOT NULL CHECK(kind IN ('attempt','hint','grade','supersede','pause','resume','finish')),
 result TEXT CHECK(result IN ('pass','fail','partial','unknown')),
 help INTEGER NOT NULL CHECK(help IN (0,1)),utc TEXT NOT NULL,
 duration_ms INTEGER NOT NULL CHECK(typeof(duration_ms)='integer' AND duration_ms>=0),
 payload TEXT NOT NULL,parent_id TEXT,
 UNIQUE(id,session_id), CHECK(parent_id IS NULL OR parent_id<>id),
 CHECK((kind IN ('grade','supersede'))=(parent_id IS NOT NULL)),
 CHECK((kind IN ('pause','resume','finish') AND item_id IS NULL AND pack_id IS NULL AND rev IS NULL)
   OR (kind NOT IN ('pause','resume','finish') AND item_id IS NOT NULL AND pack_id IS NOT NULL AND rev IS NOT NULL)),
 CHECK((kind IN ('attempt','grade','supersede'))=(result IS NOT NULL)),
 CHECK(kind<>'hint' OR help=1),
 FOREIGN KEY(parent_id,session_id) REFERENCES event(id,session_id),
 FOREIGN KEY(item_id,pack_id,rev) REFERENCES item
);
CREATE INDEX events_by_session ON event(session_id,utc,id);
CREATE TRIGGER check_parent BEFORE INSERT ON event WHEN NEW.parent_id IS NOT NULL
BEGIN
 SELECT RAISE(ABORT,'parent mismatch') WHERE NOT EXISTS (
    SELECT 1 FROM event p WHERE p.id=NEW.parent_id AND p.session_id=NEW.session_id
    AND p.kind IN ('attempt','grade','supersede') AND p.item_id=NEW.item_id
    AND p.pack_id=NEW.pack_id AND p.rev=NEW.rev AND p.skill=NEW.skill
    AND p.direction=NEW.direction AND p.rubric_rev=NEW.rubric_rev
 );
END;
CREATE TABLE projection(
 owner TEXT,concept_id TEXT REFERENCES concept,sense_id TEXT,register TEXT,skill TEXT,
 direction TEXT,rubric_rev INTEGER CHECK(typeof(rubric_rev)='integer' AND rubric_rev>0),
 model_rev TEXT,state TEXT NOT NULL,due_utc TEXT,
 PRIMARY KEY(owner,concept_id,sense_id,register,skill,direction,rubric_rev,model_rev)
) WITHOUT ROWID;
PRAGMA user_version=2;
COMMIT;
