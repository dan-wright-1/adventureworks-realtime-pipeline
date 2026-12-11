-- Stop loading when you're done with a demo run. Skipped runs cost nothing,
-- but suspending makes it explicit.
use role adventure_role;
use schema adventure_db.raw_ext;
alter task load_raw_tables suspend;
alter warehouse adventure_wh suspend;
show tasks in schema adventure_db.raw_ext;
