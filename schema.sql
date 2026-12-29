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
  file        INTEGER PRIMARY KEY,  -- Savannah's file number
  bug         INTEGER NOT NULL REFERENCES bugs (bug),
  comment     INTEGER,              -- the comment that brought it, if known
  name        TEXT NOT NULL,
  uploader    TEXT,
  type        TEXT,
  description TEXT,                 -- written by the uploader, often empty
  bytes       INTEGER,              -- exact size; NULL if not mirrored
  sha256      TEXT,
  contents    TEXT,                 -- of text files; NULL for any other
  archive     TEXT                  -- the archive that holds the file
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
  tracker    TEXT NOT NULL,         -- of the other item: bugs, patch, task or
                                    -- support, as in its address
  depends_on INTEGER NOT NULL,
  PRIMARY KEY (bug, tracker, depends_on)
);

-- The reports still to be fetched, because they are new or have changed.
CREATE TABLE pending (
  bug    INTEGER PRIMARY KEY,
  since  TEXT NOT NULL,             -- when it was put here
  reason TEXT                       -- why the last attempt failed, if one did
);

CREATE INDEX attachments_bug ON attachments (bug);

-- Everything that can be searched: one row per title, comment and text
-- attachment.  The indexes let the full-text index find a row by its id.
CREATE VIEW texts (id, bug, source, text) AS
  SELECT bug * 100000 + 99999, bug, 'title', title FROM bugs
  UNION ALL
  SELECT bug * 100000 + number, bug, 'comment ' || number, text FROM comments
  UNION ALL
  SELECT -file, bug, 'file ' || file, contents FROM attachments
    WHERE contents IS NOT NULL;

CREATE INDEX bugs_id ON bugs (bug * 100000 + 99999);
CREATE INDEX comments_id ON comments (bug * 100000 + number);
CREATE INDEX attachments_id ON attachments (-file);

-- The full-text index.  It holds the words only and reads the text itself from
-- the view above, so whoever changes the tables must update it too.  Words are
-- indexed by their English stem: "crash" finds "crashes" and "crashed" as well.
CREATE VIRTUAL TABLE search USING fts5 (
  bug UNINDEXED,
  source UNINDEXED,
  text,
  content = 'texts',
  content_rowid = 'id',
  tokenize = 'porter unicode61'
);
