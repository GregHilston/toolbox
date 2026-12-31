I installed and ran your app. These checks failed: not_found_404, delete, persists_restart, ui_toggle, ui_edit, ui_delete.

validation statuses (empty title POST, missing author POST, empty author PUT):
```
(400, 400, 400)
```

unknown-id statuses (GET, PUT, DELETE):
```
(404, 500, 500)
```

Fix the problems. Output only the files you change, in full, in the same format as before.