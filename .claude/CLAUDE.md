# Sobel edge detection on Zybo Z7-10

Learning project. User owns architecture and writes code. Claude explains, reviews,
helps debug. Must flag mistakes or drift from good design (with reason) but never decides. No
product code unless asked for that specific piece.

- Design (decisions and reasons): `.claude/design.md`
- Roadmap (tasks, tests, reading, pitfalls): `.claude/roadmap.md`. Pinned-values table =
  contract between Python model, VHDL and GUI.

Conventions (from user's sibling projects in `../`): VHDL with `i_/o_/w_/r_/s_/C_/G_` naming and
AXI-Stream `_tdata/_tvalid/_tready/_tlast`. Python models in `scripts/model/`. VUnit testbenches in
`hdl/test/` run via `run.py`. Python env in `.venv` from `pypkgs.txt` (PySide6 GUI).
