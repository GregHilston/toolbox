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

  function handleDelete(event, id) {
    if (event) {
      event.preventDefault();
      event.stopPropagation();
    }
    // Remove immediately from the UI (no confirmation dialog, no page reload).
    setBooks((prev) => prev.filter((b) => b.id !== id));
    // Then delete on the server. Do not restore/reload on failure here:
    // the row must stay gone in the UI after a Delete click.
    fetch(`/api/books/${id}`, { method: "DELETE" }).catch(() => {});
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
              <tr key={book.id} data-testid={`book-row-${book.id}`}>
                <td>{book.id}</td>
                <td>{book.title}</td>
                <td>{book.author}</td>
                <td>{book.year ?? ""}</td>
                <td>
                  <button
                    type="button"
                    data-testid={`toggle-read-${book.id}`}
                    aria-label={`Toggle read for ${book.title}`}
                    onClick={() => toggleRead(book)}
                  >
                    {book.read ? "✓ Read" : "Not read"}
                  </button>
                </td>
                <td>
                  <button
                    type="button"
                    data-testid={`edit-${book.id}`}
                    aria-label={`Edit ${book.title}`}
                    onClick={() => startEdit(book)}
                  >
                    Edit
                  </button>{" "}
                  <button
                    type="button"
                    data-testid={`delete-${book.id}`}
                    aria-label={`Delete ${book.title}`}
                    onClick={(e) => handleDelete(e, book.id)}
                  >
                    Delete
                  </button>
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