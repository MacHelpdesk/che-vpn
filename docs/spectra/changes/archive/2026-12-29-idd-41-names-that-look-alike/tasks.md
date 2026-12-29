## 1. Behaviour

- [x] 1.1 Names; tests `aTextOfferedAsANameIsAcceptedOrRefused`, `aLetterOfAnotherScriptDoesNotMakeAnotherName`, `theRulesDoNotStopEveryWayOfWritingAnAddress`, marker `spectra-scenario: stored-state / Two names look the same`. Requirement: A connection can carry a name that follows one set of rules.
- [x] 1.2 Replies and hints; tests `theRenameToolSetsOrClearsTheName`, `theRenameToolStatesWhatItChanges`, `theManagementToolsStateWhatTheyChange`, marker `spectra-scenario: mcp-tools / A client renames a connection`. Requirement: The rename tool sets or clears the name of a connection.
- [x] 1.3 Labels; test `theFieldsOfTheAddDialogShowWhatTheyAreGiven`, marker `spectra-scenario: mcp-tools / The dialog says what a name is and why one was refused / fields of the add dialog`. Requirement: The add dialog takes an optional name.
- [x] 1.4 `make test` passes; verification: its exit status is 0.
