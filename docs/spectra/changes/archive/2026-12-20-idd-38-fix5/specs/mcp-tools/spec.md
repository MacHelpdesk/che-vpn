## MODIFIED Requirements

### Requirement: The add dialog takes an optional name

The add dialog SHALL have a second field for the name of the connection. The field is optional: with an empty name the connection is added without a name. A name that the rules of the capability stored-state refuse SHALL NOT be stored and the address SHALL NOT be stored either; the dialog SHALL ask again and state the rules of a name. When it asks again after a refused name, the dialog SHALL show the address and the name that were typed, so that the address, which was accepted, is not typed again. When it asks again after a refused address, the address field SHALL be empty, as it was before names existed, and the name that was typed SHALL be shown. A name is looked at only for an address that is accepted and not yet configured, and before the limit of sixty-four connections. An address that is already configured SHALL be reported as existing and the name of that connection SHALL NOT be changed, whatever was typed in the name field. The dialog SHALL say that the name is shown to the AI and must not hold an address, an account name or a password. The terminal command `add` SHALL NOT take a name.

The dialog SHALL be put together by one function, which the program uses each time it asks and a test calls without showing a window: the function is given the text of a refusal, the address and the name to show, and returns the dialog with its two fields. The address field comes first and takes the keyboard, the name field follows, each shows the text it was given, the two fields are what the dialog shows below its text, the text of the dialog begins with the refusal, and the dialog has the two buttons 新增 and 取消.

The loop that asks again SHALL be given the function that shows one dialog and returns the answer: the program gives the one that opens the modal window, a test gives one that answers without a window. After a refused name the next dialog begins with the rules of a name and shows the accepted address and the name as typed; after a refused address it begins with the rules of an address and shows an empty address field; when the time is over before a dialog is shown, none is shown.

No executable check: what happens while the modal window is open (that it comes to the front, that the timer ends it when its time is over) needs a window of the login program that runs, and is reviewed by reading `modal` in Sources/CheVPNLogin/AddEntry.swift.

#### Scenario: The person submits an address and a name in the dialog

- **WHEN** the address and the name of the dialog are submitted
- **THEN** the result and the stored name are the ones of the Example

##### Example: address and name submitted in the dialog

| Submitted address | Submitted name | Settings before | Result | Stored afterwards |
| ----------------- | -------------- | --------------- | ------ | ----------------- |
| `https://vpn.example.org/portal` | `臺大` | no connection | added | that address, named `臺大` |
| `https://vpn.example.org/portal` | empty | no connection | added | that address, no name |
| `https://vpn.example.org/portal` | two spaces | no connection | added | that address, no name |
| `https://vpn.example.org/portal` | `vpn.example.org` | no connection | name not accepted | nothing stored |
| `https://other.example.org/` | `臺大` | another connection is named `臺大` | name not accepted | nothing stored |
| `http://vpn.example.org/portal` | `臺大` | no connection | address not accepted | nothing stored |
| `https://vpn.example.org/portal` | `Lab` | that address is configured, named `臺大` | existing, the same identifier | still named `臺大` |
| `https://vpn.example.org/portal` | `Lab` | that address is configured, no name | existing, the same identifier | still no name |
| `https://vpn.example.org/portal` | `vpn.example.org` | that address is configured, named `臺大` | existing, the same identifier | still named `臺大` |
| `https://new.example.org/` | `vpn.example.org` | sixty-four other connections | name not accepted | nothing stored |
| `https://new.example.org/` | `Lab` | sixty-four other connections | limit reached | nothing stored |



#### Scenario: The dialog says what a name is and why one was refused

- **WHEN** the texts of the dialog about the name are read
- **THEN** they hold what the Example says

##### Example: texts of the dialog about the name

| Text | Holds |
| ---- | ----- |
| the note about the name | that the name is optional, that it is shown to the AI, and 網址, 帳號 and 密碼 as what it must not hold |
| what the dialog says after a refused name | the rules of a name, and that the address was not stored either |

##### Example: what the dialog shows when it asks again

| Result of the submitted texts | Address shown next | Name shown next |
| ----------------------------- | ------------------ | --------------- |
| address not accepted | empty | what was typed |
| name not accepted | what was typed | what was typed |



##### Example: fields of the add dialog

- **GIVEN** the fields are built for the address `https://vpn.example.org/portal` and the name `臺大`
- **WHEN** they are read without opening a window
- **THEN** the address field shows `https://vpn.example.org/portal` and has the placeholder `https://`, the name field shows `臺大` and has a placeholder that says 選填, the address field is the one that takes the keyboard, the tab key goes from the address field to the name field and back, and both fields are inside the view the dialog shows

##### Example: the dialog as it is put together

- **GIVEN** the dialog is put together with the refusal text about a name, the address `https://vpn.example.org/portal` and the name `vpn.example.org`
- **WHEN** it is read without showing it
- **THEN** its text begins with the refusal text, the view below its text holds the address field showing `https://vpn.example.org/portal` and the name field showing `vpn.example.org`, the field that takes the keyboard first is the address field, and its buttons are 新增 and 取消 in that order

##### Example: what the program shows after each answer

| Showing | Typed address | Typed name | The next showing begins with | Address shown next | Name shown next |
| ------- | ------------- | ---------- | ---------------------------- | ------------------ | --------------- |
| first | `https://vpn.example.org/portal` | `vpn.example.org` | the rules of a name | `https://vpn.example.org/portal` | `vpn.example.org` |
| second | `http://vpn.example.org/` | `Lab` | the rules of an address | empty | `Lab` |
| third | the person cancels | | no further showing; nothing was stored | | |
