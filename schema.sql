-- The database of the bug tracker mirror.
--
-- Field values are kept exactly as Savannah words them.  Times are UTC,
-- written YYYY-MM-DD HH:MM:SS.  The history gives dates only.

CREATE TABLE bugs (
  bug              INTEGER PRIMARY KEY,
  title            TEXT NOT NULL,
  submitter_name   TEXT,
  submitter_login  TEXT,
  submitted        TEXT,
  category         TEXT,
  severity         TEXT,
  priority         TEXT,
  item_group       TEXT,
  status           TEXT,
  open_closed      TEXT,
  assigned_to      TEXT,
  originator_name  TEXT,
  release          TEXT,
  operating_system TEXT,
  fixed_release    TEXT,
  planned_release  TEXT,
  votes            INTEGER,
  fetched          TEXT NOT NULL    -- when the page was read
);

CREATE TABLE comments (
  bug          INTEGER NOT NULL REFERENCES bugs (bug),
  number       INTEGER NOT NULL,    -- 0 is the original submission
  date         TEXT,
  author_name  TEXT,
  author_login TEXT,
  role         TEXT,                -- such as Group Member
  html         TEXT,                -- the comment as it stands on the page
  text         TEXT,                -- the same without markup, for searching
  PRIMARY KEY (bug, number)
);

CREATE TABLE attachments (
  file     INTEGER PRIMARY KEY,     -- Savannah's file number
  bug      INTEGER NOT NULL REFERENCES bugs (bug),
  comment  INTEGER,                 -- the comment that brought it, if known
  name     TEXT NOT NULL,
  uploader TEXT,
  type     TEXT,
  bytes    INTEGER,                 -- exact size of the file
  sha256   TEXT,
  contents TEXT,                    -- of text files; NULL for any other
  archive  TEXT                     -- the archive that holds the file
);

CREATE TABLE history (
  bug        INTEGER NOT NULL REFERENCES bugs (bug),
  position   INTEGER NOT NULL,      -- order on the page, 1 is the newest
  date       TEXT,
  changed_by TEXT,
  field      TEXT,
  old_value  TEXT,
  new_value  TEXT,
  PRIMARY KEY (bug, position)
);

CREATE TABLE dependencies (
  bug        INTEGER NOT NULL REFERENCES bugs (bug),
  depends_on INTEGER NOT NULL,
  PRIMARY KEY (bug, depends_on)
);

-- The full-text index: one row per title, comment and text attachment.
CREATE VIRTUAL TABLE search USING fts5 (
  bug UNINDEXED,
  source UNINDEXED,                 -- title, comment N or file N
  text
);
