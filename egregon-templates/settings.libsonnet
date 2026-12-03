{
  // Temporary workaround for the OpenAI subscription quota through Kilo.
  // false restores the original route and the templates' automatic memory selectors.
  openai_use_codex: true,

  // Reasoning summary that the agents on the openai-codex route request, per model (INFRA-2496).
  codex_reasoning_summary: { 'gpt-6-astra': 'auto' },

  automatic_memory_enabled: false,

  // Temporary pause; true restores automatic memory injection for implementation leads.
  implementation_lead_automatic_memory: false,

  // Graph budgets of the managed recall profiles, selected by the owner (2026-11-22): max_seeds, max_new_facts (B, skeleton: the distinct new facts of an output kind over
  // all its lines), max_facts_per_step (N, skeleton: the width of one source-line step), max_neighbors (K, semantic neighbours per selected support and free root). The
  // templates write them as explicit fields of each managed MemoryProjection (spec.recall.<kind>.graph); the projection is the runtime authority and may override them.
  recall_graph: { max_seeds: 16, max_new_facts: 18, max_facts_per_step: 4, max_neighbors: 32 },
}
