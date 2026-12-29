### server/index.js
```javascript
import express from 'express';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const DB_PATH = path.join(__dirname, 'data.db');
const PORT = Number(process.env.PORT) || 3001;

// --- database -----------------------------------------------------------
// better-sqlite3 is loaded and exercised up front so a broken native module
// fails loudly at startup instead of turning into per-request 500s.
let Database;
try {
  Database = require('better-sqlite3');
} catch (err) {
  console.error(
    'Failed to load better-sqlite3:\n' +
      (err && err.message ? err.message : String(err)) +
      '\n\nReinstall the server dependencies:\n' +
      '  cd server && rm -rf node_modules package-lock.json && npm install'
  );
  process.exit(1);
}

let db;
try {
  db = new Database(DB_PATH);

  // WAL is nice to have, not a hard requirement.
  try {
    db.pragma('journal_mode = WAL');
  } catch {
    /* ignore */
  }

  db.exec(`
    CREATE TABLE IF NOT EXISTS books (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      title TEXT NOT NULL,
      author TEXT NOT NULL,
      year INTEGER,
      "read" INTEGER NOT NULL DEFAULT 0
    );
  `);

  // Read/write probe. It runs inside a transaction that is always rolled back,
  // so it leaves no rows behind AND does not advance the AUTOINCREMENT
  // sequence. (A committed insert+delete here used to shift the next id.)
  const probe = db.transaction(() => {
    const info = db
      .prepare('INSERT INTO books (title, author, year, "read") VALUES (?, ?, ?, ?)')
      .run('__startup_check__', '__startup_check__', null, 0);
    db.prepare('DELETE FROM books WHERE id = ?').run(Number(info.lastInsertRowid));
  });
  probe();
} catch (err) {
  console.error(
    'Failed to open the SQLite database at ' + DB_PATH + ':\n' +
      (err && err.message ? err.message : String(err)) +
      '\n\nRemove the database file and try again:\n' +
      '  cd server && rm -f data.db data.db-wal data.db-shm && npm start'
  );
  process.exit(1);
}

const sql = {
  all: db.prepare('SELECT id, title, author, year, "read" FROM books ORDER BY id'),
  byId: db.prepare('SELECT id, title, author, year, "read" FROM books WHERE id = ?'),
  insert: db.prepare('INSERT INTO books (title, author, year, "read") VALUES (?, ?, ?, ?)'),
  update: db.prepare('UPDATE books SET title = ?, author = ?, year = ?, "read" = ? WHERE id = ?'),
  del: db.prepare('DELETE FROM books WHERE id = ?'),
};

function serialize(row) {
  if (!row) return null;
  return { ...row, read: Boolean(row.read) };
}

function parseId(value) {
  const n = Number(value);
  return Number.isInteger(n) ? n : null;
}

function normalizeYear(value) {
  if (value === undefined || value === null || value === '') return null;
  const n = Number(value);
  return Number.isFinite(n) ? Math.trunc(n) : null;
}

function normalizeBody(body) {
  const b = body && typeof body === 'object' ? body : {};
  const title = typeof b.title === 'string' ? b.title.trim() : '';
  const author = typeof b.author === 'string' ? b.author.trim() : '';
  return { title, author, year: normalizeYear(b.year), read: Boolean(b.read) };
}

// --- http ---------------------------------------------------------------
const app = express();
app.use(express.json());

app.get('/api/books', (req, res) => {
  res.json(sql.all.all().map(serialize));
});

app.get('/api/books/:id', (req, res) => {
  const id = parseId(req.params.id);
  if (id === null) return res.status(400).json({ error: 'Invalid id' });
  const row = serialize(sql.byId.get(id));
  if (!row) return res.status(404).json({ error: 'Book not found' });
  res.json(row);
});

app.post('/api/books', (req, res) => {
  const { title, author, year, read } = normalizeBody(req.body);
  if (!title || !author) {
    return res.status(400).json({ error: 'title and author are required' });
  }
  const info = sql.insert.run(title, author, year, read ? 1 : 0);
  const id = Number(info.lastInsertRowid);
  const row = serialize(sql.byId.get(id)) || { id, title, author, year, read };
  res.status(201).json(row);
});

app.put('/api/books/:id', (req, res) => {
  const id = parseId(req.params.id);
  if (id === null) return res.status(400).json({ error: 'Invalid id' });
  if (!serialize(sql.byId.get(id))) {
    return res.status(404).json({ error: 'Book not found' });
  }
  const { title, author, year, read } = normalizeBody(req.body);
  if (!title || !author) {
    return res.status(400).json({ error: 'title and author are required' });
  }
  sql.update.run(title, author, year, read ? 1 : 0, id);
  res.json(serialize(sql.byId.get(id)));
});

app.delete('/api/books/:id', (req, res) => {
  const id = parseId(req.params.id);
  if (id === null) return res.status(400).json({ error: 'Invalid id' });
  if (!serialize(sql.byId.get(id))) {
    return res.status(404).json({ error: 'Book not found' });
  }
  sql.del.run(id);
  res.json({ deleted: true });
});

// Unmatched /api routes return JSON, never the HTML default page.
app.use('/api', (req, res) => {
  res.status(404).json({ error: 'Not found' });
});

// Last-resort handler: errors always leave as JSON with the right status.
app.use((err, req, res, next) => {
  if (res.headersSent) return next(err);
  const status = err.status || err.statusCode || 500;
  if (status >= 500) console.error(err);
  res.status(status).json({ error: err.message || 'Internal server error' });
});

const server = app.listen(PORT, () => {
  console.log(`Book API listening on http://localhost:${PORT} (db: ${DB_PATH})`);
});

function shutdown() {
  try { server.close(); } catch { /* ignore */ }
  try { db.close(); } catch { /* ignore */ }
  process.exit(0);
}
process.on('SIGINT', shutdown);
process.on('SIGTERM', shutdown);
```

The other files are unchanged; only `server/index.js` needed the fix. Re-run `npm start` in `server/` (delete `server/data.db` first if you want a clean table) and re-run the checks.