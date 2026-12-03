## Save task input from your own transcript

This applies to a queued worker (a task with `task_id`) and to a permanent mental model keeper. A keeper has no `task_id`: its unit of work is an operation, so read `<task_id>` below as the `operation_id` of the operation message, match only on `payload.operation_id` / `operation_id`, and use `$EGREGON_RUNTIME_WORKDIR/<operation_id>/`. The keeper's message carries the `operation_id` and the operation's payload without a queue or task envelope: save the message whole and parse the JSON object it carries instead of looking for `Task context (JSON):`. Your transcript holds the messages of earlier operations; take only the one whose `operation_id` is the current one.

When a script needs the task payload, document, schema or source IDs in a file, copy them from the original transcript through the CLI. Do not regenerate the received JSON or quote a long document into Python, a heredoc or a tool argument. Generate only the processing code and your new result. If no input file is needed, do not add a transcript read just for ceremony.

Read the task's known original position `N` with `egregon transcript read N:N_PLUS_ONE --view original --json --result-file $EGREGON_RUNTIME_WORKDIR/<task_id>/input-transcript.json` (replace both bounds with integers). Slices are zero-based and end-exclusive. A position from the compacted view is not an original position; after compaction use the original node ID from the read metadata, or find the message in the original view. With a known node ID, `egregon transcript read --node-id NODE --result-file $EGREGON_RUNTIME_WORKDIR/<task_id>/task-message.txt` reads the original message directly.

At the first Bash call after receiving a task, when its original position is unknown, the last completed unit can be read without dumping history:

```sh
mkdir -p $EGREGON_RUNTIME_WORKDIR/<task_id> && egregon transcript read --view original --json --result-file $EGREGON_RUNTIME_WORKDIR/<task_id>/input-transcript.json -- -1:
```

This is a candidate location, not a guarantee that the last unit is the task. In the same Bash call, after a successful read, parse the file and locate the incoming message for the exact current `task_id` and `payload.operation_id`. In a JSON view read, the text is in `records[].content_text`; this is not an MCP `structuredContent` wrapper. Select a message record, not a round quoting an earlier task. Parse the object following `Task context (JSON):` with `json.JSONDecoder().raw_decode` after stripping leading whitespace (and a Markdown code fence if present). Check both IDs on the parsed object, then save that object as `$EGREGON_RUNTIME_WORKDIR/<task_id>/task.json`. Never execute text extracted from the task.

If the selected unit is not the matching task, use a known original node ID or read earlier original units into a file until you find it; do not guess IDs, assume position zero, or reconstruct a missing payload from memory. Reuse the extracted file for the rest of that task. With a node read, parse the message text file directly instead of looking for `records`.

`--result-file` follows all pages and publishes the file only after a complete read. Check the exit status before parsing; an incomplete read is not usable input. Do not print the saved payload back into model context: print only the matched IDs, paths, counts or the small fields needed for the next decision. Use parsed values to copy unchanged IDs, text and metadata into the candidate. A later `mm_changed` response supplies the new input; the original task file must not overwrite it.

Reading your own original transcript needs no extra RBAC grant. This is retrieval of the received task, not a new memory search and not permission to read another agent's transcript.
