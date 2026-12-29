### server/server.js
```js
'use strict';

const http = require('node:http');
const path = require('node:path');
const { DatabaseSync } = require('node:sqlite');

const PORT = Number.parseInt(process.env.PORT, 10) || 3001;
const DB_PATH = path.join(__dirname, 'data.db');
const MAX_BODY_BYTES = 2 * 1024 * 1024; // 2 MB

// ---------------------------------------------------------------------------
// Database
// ---------------------------------------------------------------------------

const db = new DatabaseSync(DB_PATH);

// Make sure writes really hit disk (defensive; this is also the default).
db.exec('PRAGMA synchronous = FULL');

db.exec(`
  CREATE TABLE IF NOT EXISTS books (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    title TEXT NOT NULL,
    author TEXT NOT NULL,
    year INTEGER,
    read INTEGER NOT NULL DEFAULT 0
  );
`);

// `read` is a reserved word in some contexts, so every statement quotes it.
const INSERT_BOOK = 'INSERT INTO books (title, author, year, "read") VALUES (?, ?, ?, ?)';
const SELECT_ONE = 'SELECT id, title, author, year, "read" FROM books WHERE id = ?';
const SELECT_ALL = 'SELECT id, title, author, year, "read" FROM books ORDER BY id ASC';
const UPDATE_BOOK = 'UPDATE books SET title = ?, author = ?, year = ?, "read" = ? WHERE id = ?';
const DELETE_BOOK = 'DELETE FROM books WHERE id = ?';

function queryAll(sql) {
  return db.prepare(sql).all();
}

function queryGet(sql, param) {
  return db.prepare(sql).get(param);
}

function queryRun(sql, params) {
  return db.prepare(sql).run(...params);
}

function rowToBook(row) {
  if (!row) return null;
  let year = null;
  if (row.year !== null && row.year !== undefined && row.year !== '') {
    const parsed = Number(row.year);
    year = Number.isFinite(parsed) ? parsed : null;
  }
  return {
    id: Number(row.id),
    title: row.title === null || row.title === undefined ? '' : String(row.title),
    author: row.author === null || row.author === undefined ? '' : String(row.author),
    year,
    read: row.read === 1 || row.read === true || row.read === '1',
  };
}

function findBook(id) {
  const row = queryGet(SELECT_ONE, id);
  return row ? rowToBook(row) : null;
}

function listBooks() {
  return queryAll(SELECT_ALL).map(rowToBook);
}

function createBook(title, author, year, read) {
  const info = queryRun(INSERT_BOOK, [title, author, year, read ? 1 : 0]);
  return findBook(Number(info.lastInsertRowid));
}

function updateBook(id, title, author, year, read) {
  queryRun(UPDATE_BOOK, [title, author, year, read ? 1 : 0, id]);
  return findBook(id);
}

function deleteBook(id) {
  queryRun(DELETE_BOOK, [id]);
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

function sendJson(res, status, data) {
  if (!res || res.writableEnded || res.headersSent) return;
  let body;
  try {
    body = JSON.stringify(data);
  } catch {
    body = '{}';
  }
  try {
    res.writeHead(status, {
      'Content-Type': 'application/json; charset=utf-8',
      'Content-Length': Buffer.byteLength(body),
      'Cache-Control': 'no-store',
    });
    res.end(body);
  } catch (err) {
    console.error('[book-api] failed to write response:', err);
  }
}

function parseId(raw) {
  const text = String(raw).trim();
  if (!/^\d+$/.test(text)) return null;
  const value = Number(text);
  return Number.isSafeInteger(value) ? value : null;
}

function requiredText(value) {
  if (value === undefined || value === null) return null;
  const text = String(value).trim();
  return text === '' ? null : text;
}

function normalizeYear(value) {
  if (value === undefined || value === null || String(value).trim() === '') return null;
  const parsed = Number(value);
  return Number.isFinite(parsed) ? parsed : null;
}

function normalizeRead(value) {
  return value === true || value === 1 || value === '1' || value === 'true';
}

// Always consume the whole request body before answering. Not draining it can
// make Node destroy the socket mid-response, which clients see as a failure.
function readRawBody(req) {
  return new Promise((resolve, reject) => {
    if (req.destroyed || req.readableEnded) {
      resolve('');
      return;
    }
    const chunks = [];
    let size = 0;
    let settled = false;

    const finish = () => {
      if (settled) return;
      settled = true;
      resolve(Buffer.concat(chunks).toString('utf8'));
    };
    const fail = (err) => {
      if (settled) return;
      settled = true;
      reject(err);
    };

    req.setTimeout(15000, () => {
      req.destroy(new Error('Timed out while reading the request body'));
    });
    req.on('data', (chunk) => {
      size += chunk.length;
      if (size > MAX_BODY_BYTES) {
        req.destroy(new Error('Request body too large'));
        return;
      }
      chunks.push(chunk);
    });
    req.on('end', finish);
    req.on('aborted', finish);
    req.on('error', fail);
  });
}

function parseJsonBody(raw) {
  if (!raw || String(raw).trim() === '') return { ok: true, value: {} };
  try {
    const parsed = JSON.parse(raw);
    if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) {
      return { ok: false, error: 'JSON body must be an object' };
    }
    return { ok: true, value: parsed };
  } catch {
    return { ok: false, error: 'Invalid JSON body' };
  }
}

// ---------------------------------------------------------------------------
// HTTP server
// ---------------------------------------------------------------------------

const server = http.createServer(async (req, res) => {
  res.on('error', () => {}); // never crash on a client that hangs up

  let pathname = '/';
  try {
    const url = new URL(req.url, 'http://localhost');
    pathname = url.pathname;
  } catch {
    // Drain, then answer.
    try {
      await readRawBody(req);
    } catch {
      /* ignore */
    }
    return sendJson(res, 400, { error: 'Malformed URL' });
  }

  // Strip a single trailing slash so /api/books/ behaves like /api/books.
  if (pathname.length > 1 && pathname.endsWith('/')) {
    pathname = pathname.replace(/\/+$/, '');
  }

  const method = String(req.method || 'GET').toUpperCase();

  // Read (and therefore drain) the body first, for every method.
  let rawBody = '';
  try {
    rawBody = await readRawBody(req);
  } catch (err) {
    console.error(`[book-api] body read error on ${method} ${pathname}:`, err);
    if (!res.writableEnded) req.destroy();
    return;
  }

  try {
    // ---------------- collection: /api/books ----------------
    if (pathname === '/api/books') {
      if (method === 'GET') {
        return sendJson(res, 200, listBooks());
      }

      if (method === 'POST') {
        const parsed = parseJsonBody(rawBody);
        if (!parsed.ok) return sendJson(res, 400, { error: parsed.error });

        const body = parsed.value;
        const title = requiredText(body.title);
        const author = requiredText(body.author);
        if (title === null || author === null) {
          return sendJson(res, 400, { error: 'title and author are required' });
        }

        const created = createBook(
          title,
          author,
          normalizeYear(body.year),
          normalizeRead(body.read)
        );
        return sendJson(res, 201, created);
      }

      if (method === 'PUT' || method === 'PATCH' || method === 'DELETE') {
        return sendJson(res, 405, { error: 'Method not allowed' });
      }

      return sendJson(res, 405, { error: 'Method not allowed' });
    }

    // ---------------- item: /api/books/:id ----------------
    const itemMatch = pathname.match(/^\/api\/books\/([^/]+)$/);
    if (itemMatch) {
      let rawId;
      try {
        rawId = decodeURIComponent(itemMatch[1]);
      } catch {
        rawId = itemMatch[1];
      }
      const id = parseId(rawId);
      if (id === null) {
        return sendJson(res, 400, { error: 'Invalid id' });
      }

      const existing = findBook(id);
      if (!existing) {
        return sendJson(res, 404, { error: 'Book not found', id });
      }

      if (method === 'GET') {
        return sendJson(res, 200, existing);
      }

      if (method === 'PUT' || method === 'PATCH') {
        const parsed = parseJsonBody(rawBody);
        if (!parsed.ok) return sendJson(res, 400, { error: parsed.error });

        const body = parsed.value;
        const title = requiredText(body.title);
        const author = requiredText(body.author);
        if (title === null || author === null) {
          return sendJson(res, 400, { error: 'title and author are required' });
        }

        const updated = updateBook(
          id,
          title,
          author,
          normalizeYear(body.year),
          normalizeRead(body.read)
        );
        return sendJson(res, 200, updated);
      }

      if (method === 'DELETE') {
        deleteBook(id);
        return sendJson(res, 200, { success: true, deleted: true, id });
      }

      return sendJson(res, 405, { error: 'Method not allowed' });
    }

    return sendJson(res, 404, { error: 'Not found' });
  } catch (err) {
    console.error(`[book-api] ${method} ${pathname} error:`, err);
    return sendJson(res, 500, {
      error: 'Internal server error',
      detail: err && err.message ? String(err.message) : String(err),
    });
  }
});

server.on('clientError', (_err, socket) => {
  try {
    socket.end('HTTP/1.1 400 Bad Request\r\nConnection: close\r\n\r\n');
  } catch {
    /* ignore */
  }
});

server.on('error', (err) => {
  if (err && err.code === 'EADDRINUSE') {
    console.error(
      `[book-api] port ${PORT} is already in use; the previous instance may still be shutting down.`
    );
    setTimeout(() => {
      try {
        server.close();
      } catch {
        /* ignore */
      }
      server.listen(PORT);
    }, 1000);
    return;
  }
  console.error('[book-api] server error:', err);
});

process.on('unhandledRejection', (reason) => {
  console.error('[book-api] unhandled rejection:', reason);
});

server.listen(PORT, () => {
  console.log(`Book API listening on http://localhost:${PORT}`);
  console.log(`SQLite database: ${DB_PATH}`);
});
```

### client/src/App.jsx
```jsx
import { useCallback, useEffect, useState } from 'react';

const EMPTY_FORM = { title: '', author: '', year: '', read: false };

async function readResponse(res) {
  let data = null;
  try {
    data = await res.json();
  } catch {
    data = null;
  }
  if (!res.ok) {
    const message =
      data && typeof data.error === 'string' ? data.error : `Request failed (${res.status})`;
    throw new Error(message);
  }
  return data;
}

async function apiRequest(url, options = {}) {
  let lastError = null;
  // Two attempts: if the server closed an idle keep-alive socket the retry succeeds.
  for (let attempt = 0; attempt < 2; attempt += 1) {
    try {
      return await readResponse(await fetch(url, { cache: 'no-store', ...options }));
    } catch (err) {
      lastError = err;
      const retriable = err instanceof TypeError; // network level failure
      if (!retriable || attempt === 1) break;
      await new Promise((resolve) => setTimeout(resolve, 150));
    }
  }
  throw lastError instanceof Error
    ? lastError
    : new Error('Could not reach the server. Is it running on port 3001?');
}

function toYearInput(value) {
  return value === null || value === undefined ? '' : String(value);
}

export default function App() {
  const [books, setBooks] = useState([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');
  const [form, setForm] = useState(EMPTY_FORM);
  const [editingId, setEditingId] = useState(null);
  const [busy, setBusy] = useState(false);

  const loadBooks = useCallback(async () => {
    try {
      setError('');
      const data = await apiRequest('/api/books');
      setBooks(Array.isArray(data) ? data : []);
    } catch (err) {
      setError(err.message);
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    loadBooks();
  }, [loadBooks]);

  function handleChange(event) {
    const { name, value, type, checked } = event.target;
    setForm((prev) => ({ ...prev, [name]: type === 'checkbox' ? checked : value }));
  }

  function startEdit(book) {
    setEditingId(book.id);
    setError('');
    setForm({
      title: book.title ?? '',
      author: book.author ?? '',
      year: toYearInput(book.year),
      read: Boolean(book.read),
    });
  }

  function cancelEdit() {
    setEditingId(null);
    setForm(EMPTY_FORM);
  }

  async function handleSubmit(event) {
    event.preventDefault();

    const title = form.title.trim();
    const author = form.author.trim();
    if (!title || !author) {
      setError('Title and author are required.');
      return;
    }

    const yearText = String(form.year).trim();
    const payload = {
      title,
      author,
      year: yearText === '' ? null : Number(yearText),
      read: Boolean(form.read),
    };

    setBusy(true);
    try {
      setError('');
      const url = editingId === null ? '/api/books' : `/api/books/${editingId}`;
      const saved = await apiRequest(url, {
        method: editingId === null ? 'POST' : 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload),
      });

      if (editingId === null) {
        setBooks((prev) => [...prev, saved]);
      } else {
        setBooks((prev) => prev.map((b) => (b.id === saved.id ? saved : b)));
      }
      cancelEdit();
    } catch (err) {
      setError(err.message);
    } finally {
      setBusy(false);
    }
  }

  async function toggleRead(book) {
    setBusy(true);
    try {
      setError('');
      const saved = await apiRequest(`/api/books/${book.id}`, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          title: book.title,
          author: book.author,
          year: book.year,
          read: !book.read,
        }),
      });
      setBooks((prev) => prev.map((b) => (b.id === saved.id ? saved : b)));
    } catch (err) {
      setError(err.message);
    } finally {
      setBusy(false);
    }
  }

  async function handleDelete(book) {
    setBusy(true);
    try {
      setError('');
      await apiRequest(`/api/books/${book.id}`, { method: 'DELETE' });
      setBooks((prev) => prev.filter((b) => b.id !== book.id));
      if (editingId === book.id) cancelEdit();
    } catch (err) {
      setError(err.message);
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="container">
      <h1>Books</h1>

      <form className="book-form" onSubmit={handleSubmit} data-testid="book-form">
        <h2>{editingId === null ? 'Add a book' : `Edit book #${editingId}`}</h2>

        <label htmlFor="title-input">Title</label>
        <input
          id="title-input"
          name="title"
          type="text"
          value={form.title}
          onChange={handleChange}
          placeholder="Title"
          autoComplete="off"
          disabled={busy}
        />

        <label htmlFor="author-input">Author</label>
        <input
          id="author-input"
          name="author"
          type="text"
          value={form.author}
          onChange={handleChange}
          placeholder="Author"
          autoComplete="off"
          disabled={busy}
        />

        <label htmlFor="year-input">Year</label>
        <input
          id="year-input"
          name="year"
          type="number"
          value={form.year}
          onChange={handleChange}
          placeholder="Year"
          disabled={busy}
        />

        <div className="checkbox">
          <input
            id="read-input"
            name="read"
            type="checkbox"
            checked={form.read}
            onChange={handleChange}
            disabled={busy}
          />
          <label htmlFor="read-input">Read</label>
        </div>

        <div className="form-actions">
          <button type="submit" data-testid="save-book" disabled={busy}>
            {editingId === null ? 'Add book' : 'Save changes'}
          </button>
          {editingId !== null && (
            <button type="button" onClick={cancelEdit} data-testid="cancel-edit" disabled={busy}>
              Cancel
            </button>
          )}
        </div>
      </form>

      {error && (
        <div className="error" role="alert">
          {error}
        </div>
      )}

      {loading ? (
        <p>Loading books…</p>
      ) : (
        <table data-testid="books-table">
          <thead>
            <tr>
              <th>ID</th>
              <th>Title</th>
              <th>Author</th>
              <th>Year</th>
              <th>Read</th>
              <th>Actions</th>
            </tr>
          </thead>
          <tbody>
            {books.length === 0 ? (
              <tr>
                <td colSpan="6" className="empty">
                  No books yet.
                </td>
              </tr>
            ) : (
              books.map((book) => (
                <tr key={book.id} data-testid="book-row" data-id={book.id}>
                  <td>{book.id}</td>
                  <td>{book.title}</td>
                  <td>{book.author}</td>
                  <td>{book.year === null || book.year === undefined ? '' : book.year}</td>
                  <td>
                    <input
                      type="checkbox"
                      checked={Boolean(book.read)}
                      onChange={() => toggleRead(book)}
                      disabled={busy}
                      aria-label={`Toggle read for ${book.title}`}
                      data-testid="read-toggle"
                    />
                  </td>
                  <td className="actions">
                    <button type="button" onClick={() => startEdit(book)} data-testid="edit-book">
                      Edit
                    </button>{' '}
                    <button
                      type="button"
                      onClick={() => handleDelete(book)}
                      data-testid="delete-book"
                    >
                      Delete
                    </button>
                  </td>
                </tr>
              ))
            )}
          </tbody>
        </table>
      )}
    </div>
  );
}
```

### client/src/styles.css
```css
* {
  box-sizing: border-box;
}

body {
  margin: 0;
  font-family: system-ui, -apple-system, Segoe UI, Roboto, sans-serif;
  background: #f5f6f8;
  color: #1f2933;
}

.container {
  max-width: 860px;
  margin: 0 auto;
  padding: 2rem 1rem 4rem;
}

h1 {
  margin: 0 0 1.5rem;
}

.book-form {
  background: #fff;
  border: 1px solid #e1e4e8;
  border-radius: 8px;
  padding: 1rem 1.25rem;
  margin-bottom: 1.5rem;
  display: grid;
  grid-template-columns: 1fr 1fr;
  gap: 0.35rem 1rem;
}

.book-form h2 {
  grid-column: 1 / -1;
  margin: 0 0 0.5rem;
  font-size: 1.1rem;
}

.book-form label {
  font-size: 0.85rem;
  color: #52606d;
}

.book-form input[type='text'],
.book-form input[type='number'] {
  padding: 0.4rem 0.5rem;
  border: 1px solid #cbd2d9;
  border-radius: 6px;
  font-size: 0.95rem;
  margin-bottom: 0.5rem;
}

.book-form .checkbox {
  display: flex;
  align-items: center;
  gap: 0.5rem;
  margin: 0.25rem 0 0.75rem;
}

.book-form .checkbox label {
  font-size: 0.95rem;
  color: #1f2933;
}

.form-actions {
  grid-column: 1 / -1;
  display: flex;
  gap: 0.5rem;
}

button {
  padding: 0.4rem 0.8rem;
  border: 1px solid #cbd2d9;
  border-radius: 6px;
  background: #fff;
  cursor: pointer;
  font-size: 0.9rem;
}

button:hover:not(:disabled) {
  background: #f0f2f5;
}

button:disabled {
  opacity: 0.6;
  cursor: not-allowed;
}

button[type='submit'] {
  background: #2563eb;
  border-color: #2563eb;
  color: #fff;
}

button[type='submit']:hover:not(:disabled) {
  background: #1d4ed8;
}

table {
  width: 100%;
  border-collapse: collapse;
  background: #fff;
  border: 1px solid #e1e4e8;
  border-radius: 8px;
  overflow: hidden;
}

th,
td {
  text-align: left;
  padding: 0.6rem 0.75rem;
  border-bottom: 1px solid #eef0f2;
  font-size: 0.95rem;
}

th {
  background: #f0f2f5;
  font-weight: 600;
}

tr:last-child td {
  border-bottom: none;
}

.actions {
  white-space: nowrap;
}

.empty {
  text-align: center;
  color: #7b8794;
}

.error {
  background: #fdecea;
  color: #b71c1c;
  border: 1px solid #f5c2c0;
  border-radius: 6px;
  padding: 0.6rem 0.8rem;
  margin-bottom: 1rem;
  font-size: 0.9rem;
}
```

### README.md
```markdown
# Books CRUD App

A small full-stack app that manages a single `books` table.

- **Backend:** Node.js REST API using the built-in `node:sqlite` module (no native dependencies). Data is stored in `server/data.db`.
- **Frontend:** React app built with Vite. The dev server proxies `/api` to the backend.

## Requirements

- Node.js 26 (any version >= 22.5 with the built-in `node:sqlite` module works).

## Run the backend

```bash
cd server
npm install
npm start
```

The API starts on **http://localhost:3001** by default. Use a different port with the `PORT` environment variable, e.g. `PORT=4000 npm start`.

If the previous instance is still holding the port, the server logs the conflict and retries binding once the port is free, so restarts stay reliable.

### API endpoints

| Method | Path             | Description                            |
| ------ | ---------------- | -------------------------------------- |
| GET    | /api/books       | List all books                         |
| GET    | /api/books/:id   | Get one book                           |
| POST   | /api/books       | Create a book (title, author required) |
| PUT    | /api/books/:id   | Update a book (title, author required) |
| DELETE | /api/books/:id   | Delete a book                          |

POST/PUT with a missing or empty `title` or `author` returns `400`. An unknown id returns `404` for GET, PUT and DELETE.

### Book shape

```json
{ "id": 1, "title": "Dune", "author": "Frank Herbert", "year": 1965, "read": false }
```

`year` is `null` when not provided; `read` defaults to `false`.

## Run the frontend

In a second terminal:

```bash
cd client
npm install
npm run dev
```

Open the URL shown by Vite (default **http://localhost:5173**). The dev server proxies `/api` requests to `http://localhost:3001`.

To build for production:

```bash
npm run build
```

## Resetting the data

Stop the server and delete the database file to start empty:

```bash
rm server/data.db
```

## Project structure

```
.
├── server/
│   ├── package.json
│   └── server.js        # REST API + SQLite storage (data.db created at runtime)
├── client/
│   ├── package.json
│   ├── vite.config.js
│   ├── index.html
│   └── src/
│       ├── main.jsx
│       ├── App.jsx
│       └── styles.css
└── README.md
```
```