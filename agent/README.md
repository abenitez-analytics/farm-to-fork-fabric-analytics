## AI layer: natural-language access (designed and validated)

**Goal.** Let a non-technical person ask questions such as *"What was the breach rate by distribution center in 2025?"* or *"Which customers received lot LOT-000354?"* and get answers grounded in the Gold layer.

**Status, stated plainly.** The Fabric Data Agent is **designed and validated, but not deployed**: creating one requires tenant settings that only a Fabric admin can enable, and that was not possible in this environment. Everything else needed is in this folder, so deployment is a copy-and-paste task once the setting is on.

**What is in `docs/ai-layer/`**
| File | Purpose |
|---|---|
| `10_data_agent_setup.md` | Step-by-step setup, the agent instructions (definitions, rules, what the data cannot answer), the data source instructions (table grain, join rules) and 8 example question/SQL pairs. |
| `ai_layer_validation.sql` | Runs the checks behind those examples against the Warehouse and compares each with the value verified in Python, DAX and the Power BI report. |
| `images/ai_layer_validation.png` | Screenshot of the validation result (all PASS). |

**Design decisions**
- **Warehouse as the source (T-SQL), not the semantic model.** Warehouse sources accept instructions and example queries. For semantic models, DAX generation depends on the model's own AI settings, so there is less control from the agent.
- **Scoped to 10 tables.** A small, clear schema gives more reliable answers than exposing everything.
- **Business definitions live in the instructions**, not in the user's head: what counts as a breach, how compliance and waste are computed, and which date column to use.
- **Refusals are part of the design.** The instructions tell the agent to say "not available" for waste by farm (sales have no farm link), for breach duration, and to make no causal claim about freshness and waste.

**Test plan** (9 questions with expected answers is in the setup file): includes two deliberate refusal tests.

**Next step when permitted:** create the agent, paste the two instruction blocks, add the example queries, run the test questions, then publish.
