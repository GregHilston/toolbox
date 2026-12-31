I installed and ran your app. These checks failed: persists_restart, ui_delete.

validation statuses (empty title POST, missing author POST, empty author PUT):
```
(400, 400, 400)
```

unknown-id statuses (GET, PUT, DELETE):
```
(404, 404, 404)
```

Fix the problems. Output only the files you change, in full, in the same format as before.