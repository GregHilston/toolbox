I installed and ran your app. These checks failed: get_one, update, validation_400, not_found_404, delete, persists_restart, ui_list, ui_create, ui_toggle, ui_edit, ui_delete.

validation statuses (empty title POST, missing author POST, empty author PUT):
```
(400, 400, 500)
```

unknown-id statuses (GET, PUT, DELETE):
```
(500, 500, 500)
```

ui test:
```
undefined:1
<!DOCTYPE html>
^

SyntaxError: Unexpected token '<', "<!DOCTYPE "... is not valid JSON
    at JSON.parse (<anonymous>)
    at parseJSONFromBytes (node:internal/deps/undici/undici:5738:19)
    at successSteps (node:internal/deps/undici/undici:5719:27)
    at fullyReadBody (node:internal/deps/undici/undici:4609:9)
    at process.processTicksAndRejections (node:internal/process/task_queues:105:5)
    at async consumeBody (node:internal/deps/undici/undici:5728:7)
    at async /private/tmp/claude-502/-Users-ghilston-Git-toolbox/5e2fc070-737a-4f3a-9800-bd10fa0a440a/scratchpad/bench/crud/ui_test.js:35:5

Node.js v22.13.1
```

Fix the problems. Output only the files you change, in full, in the same format as before.