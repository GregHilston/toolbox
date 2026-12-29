### server/package.json
```json
{
  "name": "books-server",
  "version": "1.0.0",
  "description": "REST API for books using Node.js and SQLite",
  "type": "module",
  "main": "server.js",
  "scripts": {
    "start": "node server.js"
  },
  "engines": {
    "node": ">=22"
  },
  "license": "MIT"
}
```

### server/server.js
```js
import { createServer } from "node:http";
import { DatabaseSync } from "node:sqlite";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";

const __dirname = dirname(fileURLToPath(import.meta.url));
const PORT = process.env.PORT ? Number(process.env.PORT) : 3001;
const dbPath = join(__dirname, "data.db");

const db = new DatabaseSync(dbPath);

db.exec(`
  CREATE TABLE IF NOT EXISTS books (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    title TEXT NOT NULL,
    author TEXT NOT NULL,
    year INTEGER,
    read INTEGER NOT NULL DEFAULT 0
  )
`);

function rowToBook(row) {
  if (!row) return null;
  return {
    id: row.id,
    title: row.title,
    author: row.author,
    year: row.year ?? null,
    read: Boolean(row.read),
  };
}

function sendJson(res, status, payload) {
  const body = JSON.stringify(payload);
  res.writeHead(status, {
    "Content-Type": "application/json",
    "Content-Length": Buffer.byteLength(body),
  });
  res.end(body);
}

function readBody(req) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    req.on("data", (chunk) => chunks.push(chunk));
    req.on("end", () => {
      if (chunks.length === 0) return resolve({});
      try {
        resolve(JSON.parse(Buffer.concat(chunks).toString("utf8")));
      } catch {
        reject(new Error("Invalid JSON"));
      }
    });
    req.on("error", reject);
  });
}

function isMissingOrEmpty(value) {
  return typeof value !== "string" || value.trim() === "";
}

function parseYear(value) {
  if (value === null || value === undefined || value === "") return null;
  const n = Number(value);
  if (!Number.isInteger(n)) return undefined; // invalid marker
  return n;
}

function parseRead(value, fallback = false) {
  if (value === undefined) return fallback;
  if (typeof value === "boolean") return value ? 1 : 0;
  if (value === 1 || value === "1" || value === "true") return 1;
  if (value === 0 || value === "0" || value === "false") return 0;
  return fallback ? (fallback ? 1 : 0) : 0;
}

const server = createServer(async (req, res) => {
  try {
    const url = new URL(req.url, `http://${req.headers.host || "localhost"}`);
    const parts = url.pathname.split("/").filter(Boolean); // ["api","books", ":id"?]

    if (parts[0] !== "api" || parts[1] !== "books" || parts.length > 3) {
      return sendJson(res, 404, { error: "Not found" });
    }

    // GET /api/books
    if (req.method === "GET" && parts.length === 2) {
      const rows = db.prepare("SELECT * FROM books ORDER BY id").all();
      return sendJson(res, 200, rows.map(rowToBook));
    }

    // POST /api/books
    if (req.method === "POST" && parts.length === 2) {
      let body;
      try {
        body = await readBody(req);
      } catch {
        return sendJson(res, 400, { error: "Invalid JSON" });
      }
      if (isMissingOrEmpty(body.title) || isMissingOrEmpty(body.author)) {
        return sendJson(res, 400, { error: "title and author are required" });
      }
      const year = parseYear(body.year);
      if (year === undefined) {
        return sendJson(res, 400, { error: "year must be an integer" });
      }
      const info = db
        .prepare("INSERT INTO books (title, author, year, read) VALUES (?, ?, ?, ?)")
        .run(body.title.trim(), body.author.trim(), year, parseRead(body.read, false));
      const row = db.prepare("SELECT * FROM books WHERE id = ?").get(Number(info.lastInsertRowid));
      return sendJson(res, 201, rowToBook(row));
    }

    // Routes with :id
    const id = Number(parts[2]);
    if (!Number.isInteger(id)) {
      return sendJson(res, 404, { error: "Book not found" });
    }

    // GET /api/books/:id
    if (req.method === "GET" && parts.length === 3) {
      const row = db.prepare("SELECT * FROM books WHERE id = ?").get(id);
      if (!row) return sendJson(res, 404, { error: "Book not found" });
      return sendJson(res, 200, rowToBook(row));
    }

    // PUT /api/books/:id
    if (req.method === "PUT" && parts.length === 3) {
      let body;
      try {
        body = await readBody(req);
      } catch {
        return sendJson(res, 400, { error: "Invalid JSON" });
      }
      const existing = db.prepare("SELECT * FROM books WHERE id = ?").get(id);
      if (!existing) return sendJson(res, 404, { error: "Book not found" });
      if (isMissingOrEmpty(body.title) || isMissingOrEmpty(body.author)) {
        return sendJson(res, 400, { error: "title and author are required" });
      }
      const year = parseYear(body.year);
      if (year === undefined) {
        return sendJson(res, 400, { error: "year must be an integer" });
      }
      const read = parseRead(body.read, Boolean(existing.read));
      db.prepare("UPDATE books SET title = ?, author = ?, year = ?, read = ? WHERE id = ?")
        .run(body.title.trim(), body.author.trim(), year, read, id);
      const row = db.prepare("SELECT * FROM books WHERE id = ?").get(id);
      return sendJson(res, 200, rowToBook(row));
    }

    // DELETE /api/books/:id
    if (req.method === "DELETE" && parts.length === 3) {
      const existing = db.prepare("SELECT * FROM books WHERE id = ?").get(id);
      if (!existing) return sendJson(res, 404, { error: "Book not found" });
      db.prepare("DELETE FROM books WHERE id = ?").run(id);
      return sendJson(res, 200, { ok: true });
    }

    return sendJson(res, 404, { error: "Not found" });
  } catch (err) {
    console.error(err);
    return sendJson(res, 500, { error: "Internal server error" });
  }
});

server.listen(PORT, () => {
  console.log(`Server listening on port ${PORT}`);
});
```

### client/package.json
```json
{
  "name": "books-client",
  "version": "1.0.0",
  "private": true,
  "type": "module",
  "scripts": {
    "dev": "vite",
    "build": "vite build",
    "preview": "vite preview"
  },
  "dependencies": {
    "react": "^19.0.0",
    "react-dom": "^19.0.0"
  },
  "devDependencies": {
    "@vitejs/plugin-react": "^4.3.4",
    "vite": "^6.0.0"
  }
}
```

### client/vite.config.js
```js
import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

export default defineConfig({
  plugins: [react()],
  server: {
    proxy: {
      "/api": "http://localhost:3001",
    },
  },
});
```

### client/index.html
```html
<!doctype html>
<html lang="en">
  <head>
    <meta charset="UTF-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1.0" />
    <title>Books</title>
  </head>
  <body>
    <div id="root"></div>
    <script type="module" src="/src/main.jsx"></script>
  </body>
</html>
```

### client/src/main.jsx
```jsx
import React from "react";
import { createRoot } from "react-dom/client";
import App from "./App.jsx";
import "./styles.css";

createRoot(document.getElementById("root")).render(
  <React.StrictMode>
    <App />
  </React.StrictMode>
);
```

### client/src/App.jsx
```jsx
import { useEffect, useState } from "react";

const emptyForm = { title: "", author: "", year: "", read: false };

export default function App() {
  const [books, setBooks] = useState([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const [form, setForm] = useState(emptyForm);
  const [editingId, setEditingId] = useState(null);

  async function loadBooks() {
    setLoading(true);
    setError("");
    try {
      const res = await fetch("/api/books");
      if (!res.ok) throw new Error("Failed to load books");
      setBooks(await res.json());
    } catch (e) {
      setError(e.message);
    } finally {
      setLoading(false);
    }
  }

  useEffect(() => {
    loadBooks();
  }, []);

  function setField(name, value) {
    setForm((f) => ({ ...f, [name]: value }));
  }

  function startEdit(book) {
    setEditingId(book.id);
    setForm({
      title: book.title,
      author: book.author,
      year: book.year ?? "",
      read: Boolean(book.read),
    });
    window.scrollTo({ top: 0, behavior: "smooth" });
  }

  function cancelEdit() {
    setEditingId(null);
    setForm(emptyForm);
  }

  async function handleSubmit(e) {
    e.preventDefault();
    const payload = {
      title: form.title.trim(),
      author: form.author.trim(),
      year: form.year === "" ? null : Number(form.year),
      read: Boolean(form.read),
    };
    if (!payload.title || !payload.author) {
      setError("Title and author are required.");
      return;
    }
    const res = editingId
      ? await fetch(`/api/books/${editingId}`, {
          method: "PUT",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(payload),
        })
      : await fetch("/api/books", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(payload),
        });
    if (!res.ok) {
      const data = await res.json().catch(() => ({}));
      setError(data.error || "Failed to save book");
      return;
    }
    cancelEdit();
    await loadBooks();
  }

  async function toggleRead(book) {
    const res = await fetch(`/api/books/${book.id}`, {
      method: "PUT",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        title: book.title,
        author: book.author,
        year: book.year ?? null,
        read: !book.read,
      }),
    });
    if (res.ok) {
      setBooks((prev) => prev.map((b) => (b.id === book.id ? { ...b, read: !b.read } : b)));
    }
  }

  async function handleDelete(id) {
    if (!window.confirm("Delete this book?")) return;
    const res = await fetch(`/api/books/${id}`, { method: "DELETE" });
    if (res.ok) setBooks((prev) => prev.filter((b) => b.id !== id));
  }

  return (
    <main>
      <h1>Books</h1>
      {error && <p className="error" role="alert">{error}</p>}

      <form onSubmit={handleSubmit}>
        <h2>{editingId ? "Edit Book" : "Add Book"}</h2>
        <label>
          Title *
          <input value={form.title} onChange={(e) => setField("title", e.target.value)} required />
        </label>
        <label>
          Author *
          <input value={form.author} onChange={(e) => setField("author", e.target.value)} required />
        </label>
        <label>
          Year
          <input
            type="number"
            value={form.year}
            onChange={(e) => setField("year", e.target.value)}
          />
        </label>
        <label className="checkbox">
          <input
            type="checkbox"
            checked={form.read}
            onChange={(e) => setField("read", e.target.checked)}
          />{" "}
          Read
        </label>
        <div className="actions">
          <button type="submit">{editingId ? "Update" : "Create"}</button>
          {editingId && (
            <button type="button" onClick={cancelEdit}>Cancel</button>
          )}
        </div>
      </form>

      {loading ? (
        <p>Loading…</p>
      ) : books.length === 0 ? (
        <p>No books yet.</p>
      ) : (
        <table>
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
            {books.map((book) => (
              <tr key={book.id}>
                <td>{book.id}</td>
                <td>{book.title}</td>
                <td>{book.author}</td>
                <td>{book.year ?? ""}</td>
                <td>
                  <button onClick={() => toggleRead(book)} aria-label={`Toggle read for ${book.title}`}>
                    {book.read ? "✓ Read" : "Not read"}
                  </button>
                </td>
                <td>
                  <button onClick={() => startEdit(book)}>Edit</button>{" "}
                  <button onClick={() => handleDelete(book.id)}>Delete</button>
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </main>
  );
}
```

### client/src/styles.css
```css
body {
  font-family: system-ui, sans-serif;
  margin: 2rem auto;
  max-width: 900px;
  padding: 0 1rem;
  background: #fff;
  color: #111;
}
form {
  display: flex;
  flex-direction: column;
  gap: 0.75rem;
  margin-bottom: 2rem;
  padding: 1rem;
  border: 1px solid #ddd;
  border-radius: 8px;
}
label {
  display: flex;
  flex-direction: column;
  gap: 0.25rem;
}
label.checkbox {
  flex-direction: row;
  align-items: center;
}
input {
  padding: 0.5rem;
}
table {
  width: 100%;
  border-collapse: collapse;
}
th, td {
  border: 1px solid #ddd;
  padding: 0.5rem;
  text-align: left;
}
.actions {
  display: flex;
  gap: 0.5rem;
}
.error {
  color: #b00020;
}
button {
  cursor: pointer;
}
```

### README.md
```markdown
# Books CRUD App

A small full-stack CRUD app managing a `books` table (id, title, author, year, read).

## Backend

```bash
cd server
npm install
npm start
```

The API listens on `PORT` (default `3001`) and stores data in `server/data.db`.

Endpoints:

- `GET /api/books`
- `GET /api/books/:id`
- `POST /api/books`
- `PUT /api/books/:id`
- `DELETE /api/books/:id`

## Frontend

```bash
cd client
npm install
npm run dev
```

The Vite dev server proxies `/api` to `http://localhost:3001`. Build with `npm run build`.
```
