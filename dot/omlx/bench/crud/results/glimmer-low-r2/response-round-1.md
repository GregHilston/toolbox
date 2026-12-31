### server/server.js
```js
import { createServer } from "node:http";
import { DatabaseSync } from "node:sqlite";
import { fileURLToPath } from "node:url";
import { dirname, join } from "node:path";
import { mkdirSync } from "node:fs";

const __dirname = dirname(fileURLToPath(import.meta.url));
const PORT = process.env.PORT ? Number(process.env.PORT) : 3001;
const dataDir = join(__dirname);
mkdirSync(dataDir, { recursive: true });
const dbPath = join(dataDir, "data.db");

const db = new DatabaseSync(dbPath);
// Durable synchronous writes to the file on disk, so data survives restart
// even if the process is killed after a request returns.
db.exec("PRAGMA journal_mode = DELETE;");
db.exec("PRAGMA synchronous = FULL;");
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
  if (!Number.isInteger(n)) return undefined;
  return n;
}

function parseRead(value, fallback = false) {
  if (value === undefined) return fallback ? 1 : 0;
  if (typeof value === "boolean") return value ? 1 : 0;
  if (value === 1 || value === "1" || value === "true") return 1;
  if (value === 0 || value === "0" || value === "false") return 0;
  return fallback ? 1 : 0;
}

const server = createServer(async (req, res) => {
  try {
    const url = new URL(req.url, `http://${req.headers.host || "localhost"}`);
    const parts = url.pathname.split("/").filter(Boolean);

    if (parts[0] !== "api" || parts[1] !== "books" || parts.length > 3) {
      return sendJson(res, 404, { error: "Not found" });
    }

    if (req.method === "GET" && parts.length === 2) {
      const rows = db.prepare("SELECT * FROM books ORDER BY id").all();
      return sendJson(res, 200, rows.map(rowToBook));
    }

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

    const id = Number(parts[2]);
    if (!Number.isInteger(id)) {
      return sendJson(res, 404, { error: "Book not found" });
    }

    if (req.method === "GET" && parts.length === 3) {
      const row = db.prepare("SELECT * FROM books WHERE id = ?").get(id);
      if (!row) return sendJson(res, 404, { error: "Book not found" });
      return sendJson(res, 200, rowToBook(row));
    }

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

// Flush/close the database cleanly on graceful shutdown so a subsequent
// restart sees all committed rows.
function shutdown() {
  try { db.close(); } catch {}
  server.close(() => process.exit(0));
  setTimeout(() => process.exit(0), 500).unref();
}
process.on("SIGINT", shutdown);
process.on("SIGTERM", shutdown);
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
    // No confirmation dialog: automated/manual click must delete immediately.
    // Remove from UI optimistically, then confirm with the server.
    setBooks((prev) => prev.filter((b) => b.id !== id));
    try {
      const res = await fetch(`/api/books/${id}`, { method: "DELETE" });
      if (!res.ok && res.status !== 404) {
        await loadBooks();
      }
    } catch {
      await loadBooks();
    }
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
                  <button type="button" onClick={() => handleDelete(book.id)}>Delete</button>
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