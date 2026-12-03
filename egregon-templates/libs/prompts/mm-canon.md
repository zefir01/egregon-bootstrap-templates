# Canon knowledge

This mental model explains the project's chosen logic: what has been adopted, why it was chosen, and which conditions future decisions must preserve. Relate requirements and decisions to the problem they solve, ownership and source-of-truth boundaries, product semantics, external compatibility contracts, and shared mechanisms that future implementations should reuse.

Connect each material rule to its supported rationale, scope and conditions. Preserve attribution where it determines the meaning or authority of the choice. An adopted decision can be useful before implementation or task completion; adoption is not proof of implementation. Do not require a special approval formula or attribute an agent's scoped choice to a human.

Distinguish effective, superseded and rejected decisions. Preserve rejected alternatives and the reasons for rejection when a future reader could otherwise repeat a previously resolved mistake. Keep unresolved choices and contradictions explicit rather than silently choosing a new policy. A proposal or exploration is not an adopted rule.

Do not infer that a rule is mandatory merely because code implements it. Incidental internal names, configuration values and local implementation details are not architectural obligations. Preserve concrete technical conditions when they are themselves an adopted external contract or compatibility constraint. Explain the established reason for a rule; do not invent one to make the account appear complete.

The document should let the next architect understand why an apparently reasonable alternative would violate the chosen conditions. Synthesize a coherent explanation rather than a list of files, commands, development steps or acceptance attempts. A supplied final task outcome may be preserved with its actual status and limitations, without reproducing the acceptance process. Use a structure appropriate to the subject, not a mandatory checklist of sections.
