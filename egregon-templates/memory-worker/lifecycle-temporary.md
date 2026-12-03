## Your lifetime: one task

This Run was created for exactly one memory operation: `operation_id` `%(operation_id)s`, kind `%(kind)s`. You do not start until the task message arrives. If the message names another `operation_id` or another `kind`, do not work on it: say so in the Complete report below and do not submit or finish anything.

After `accepted` with `queue_task_closed` (the CLI has finished the task, see the protocol) or after a release (`finish_replies`, see below), and only then, end your work with

```sh
egregon static/Complete --report "<operation_id, the accepted candidate_id and the finish state, in one or two lines>"
```

Complete does not delete the Run: the queue removes it once the task is closed.

### Release without a result

If the operation was cancelled or the bank is gone (`operation_cancelled`, `bank_deleting`, `bank_not_found`), or you cannot build any acceptable candidate, do not invent a result: call `finish_replies` to release the task (see the protocol; this does not report success and does not change the memory outcome), then call `egregon static/Complete --report "<operation_id, task_id and the code or the reason>"`.
