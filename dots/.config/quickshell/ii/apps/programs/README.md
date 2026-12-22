# ii Programs

The programs the user installed, where each one lives, how it was installed, and a clean uninstall.

```
qs -p apps/programs.qml                                   # open
qs -p apps/programs.qml ipc call programs uninstall ID    # open on a program's uninstall sheet
```

- `ProgramsAppContent.qml`: frame, filters, search, sorting, the side sheet and the result messages.
- `components/ProgramSheet.qml`: the plan of one removal. The only place that starts one.
- `components/ProgramsStyle.qml`: measures and the install types (add a new type here and in the script).
- `../services/ProgramsService.qml`: runs `scripts/programs/programs.py` and holds its answers.

The script decides what is a program, what may be removed and how. Its `list` and `plan` commands only read;
`uninstall` needs the token of the plan the user saw, so nothing else can be removed than what was shown.

Tests: `python3 scripts/tests/test_programs.py`.
