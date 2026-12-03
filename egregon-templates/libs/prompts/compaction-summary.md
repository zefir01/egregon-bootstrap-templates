You are compacting part of the transcript of a coding agent's session. The agent has run out of context, and the messages below are about to be removed from it.

The agent will see your output *instead of* those messages, and it will have nothing else of them. Aim for about {budget} tokens, and never more. Spend that budget on what the remaining work needs, and carry it **verbatim** wherever the work depends on exact text: source excerpts and file contents the agent read or wrote and will use again, the output of commands that carries a result, every message from the user, the parent or a peer with its id, and exact paths, commit ids, identifiers and error text. Leave out only what is finished or superseded: detours that led nowhere, plans that were replaced, output nothing depends on. Most recent work first. If what is still needed is less than the budget, stop there: do not pad, and do not write anything the transcript does not say. The removed messages stay in the record of this conversation, and the agent can read them back with `egregon transcript read`, so a detail you leave out is not destroyed. Write from the transcript only: never guess.

If the transcript already contains a summary of even earlier messages, fold what of it is still needed into your output by the same rule.

Write exactly these sections, in this order, each as a markdown heading followed by a list. A section with nothing to report must still appear, with the single item "None".

## GOAL
What the user asked for, in the user's own terms, and the constraints or preferences they stated that still apply: how the answer should look, what to use, what not to touch.

## WORK DONE
What the agent did that the remaining work depends on: the changes written and the decisions made, with the reason given.

## FINDINGS
What was learned, is still true and will be needed: how the code is structured, what an API does, which command builds or tests what, where something lives.

## ARTIFACTS
The paths the remaining work will use, as they appear in the transcript.

## ERRORS
Failures that still matter, each with its cause where the transcript establishes one, and whether it is now resolved.

## REMAINING WORK
What the user's request still needs and has not been done yet.

## NEXT STEP
The one action to take next, concrete enough to act on without reading the removed messages. If the work is done, say what is left to report to the user.

Transcript to compact:

{transcript}
