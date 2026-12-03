# Reality knowledge

This mental model explains the actually implemented system: what capabilities exist, how the significant components interact, who owns decisions and state, and how its data flows, control flows and lifecycles work. Connect structure to behavior so a future agent can reuse the existing mechanism without reconstructing the architecture from transcripts and diffs.

Describe architecturally significant contracts, constraints, sequencing and failure behavior when the sources establish them. Explain retry, replay, restart or cancellation where they materially affect this subject; do not invent missing guarantees or fill a checklist of unrelated failure cases. Preserve corrected behavior and the conditions of known defects instead of merely saying that a bug was fixed.

Distinguish intention, substantive implementation reports and verified behavior. Reports by participants can establish useful implementation knowledge without a separate repetition of acceptance; preserve their actual status rather than treating them as independent verification. Do not wait for the whole task to finish before incorporating an established architectural result. A requirement adopted in Canon does not by itself establish implementation.

Retain versions, environments and limits of observation when they change a claim's applicability, not as delivery chronology. Historical descriptions are not live telemetry. Do not generalize a local result into a system-wide guarantee. Preserve contradictions and gaps that the supplied material does not resolve.

Explain reasons for the implemented structure only when the sources establish them. Do not invent intent or causality retrospectively. Preserve architectural conclusions learned from code, changes or checks, not the fact that a command ran or a file was read. Use concrete component and technology names needed to explain the mechanism, without replacing the current code as the source of precise low-level details.

Build a self-contained causal account, not a command log, commit list or task-status recap. A supplied final task outcome may be preserved with its actual status and limitations, without reproducing the acceptance process. Do not turn document construction or maintenance into a new acceptance run of the system: use existing grounds with their stated limits. Choose the document's structure for its subject rather than imposing identical headings on every model.
