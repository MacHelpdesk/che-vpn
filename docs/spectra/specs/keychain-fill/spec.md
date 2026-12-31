# keychain-fill Specification

## Purpose

What the sign-in window writes into a web page from the keychain when the person asks for it, and what it says when it does not.

## Requirements

### Requirement: The login of one page is filled in when the person asks

The sign-in window SHALL fill in the account, the password or both from the keychain only after the person pressed 從鑰匙圈填入 and confirmed the site and the fields, or by itself under the rules of the capability auto-login. The keychain SHALL be read after that confirmation only, and only for the fields that are filled in. The page SHALL be looked at again after the confirmation and before the filling; when it has changed, nothing is filled in.

A login is one form of the page that is sent to the same site with POST, that can be seen, and that has at most one field for an account and one for a password. The fields that belong to no form count together as one such form: some pages send them with a program of their own. Nothing says then where they are sent, and the confirmation SHALL tell the person so. Where a form is sent SHALL be read from the form itself, also when one of its fields has the name of that property. A button of the form that sends it to another site, with GET or into another window counts as the form doing so, also a button with an image or outside the form. A button that does not send the form, or only closes a dialog, does not count. A field for a code, for a new password or for a repeated one SHALL NOT be filled in. A form with a password goes before forms that ask for an account only: those are taken only when no password field can be seen on the whole page, because one of them can be for a forgotten password. A form with a password field for a code or a new password is not one without a password, and SHALL NOT be filled in. A form without a password SHALL be taken only when its field is marked as `username` or says that it is for an account; a field that says only that it is for an e-mail address is not enough. A form whose password field is not empty SHALL NOT be filled in. `autocomplete="off"` is about what a browser does by itself and SHALL NOT keep a field from being filled in when the person asks; beside another account field, the one with that mark is not the account. An account that is typed already SHALL be kept: when it is another one, nothing is filled in.

The window SHALL NOT choose a way to verify. It SHALL NOT send the form or press a button of the page, except by itself under the rules of the capability auto-login.

When nothing is filled in, the window SHALL say which of the reasons of the Example it was, with nothing taken from the page. When only the account was filled in, it SHALL say that no password field can be seen, which is not that the page has none, and that the button can be pressed again when there is a field for the password.

#### Scenario: The person asks for the login to be filled in

- **WHEN** the person presses 從鑰匙圈填入 on a page of the Examples
- **THEN** the fields are filled in, or the window says why not

##### Example: pages that are not filled in

| The page has | Reason |
| ------------ | ------ |
| two login forms, two forms that ask for an account only, two accounts, or two passwords in one form | more than one |
| a login form that is sent with GET, or to another site, by itself or by one of its buttons | it is not sent back to this site in a safe way |
| a password that is not empty, also when there is a form for a forgotten password beside it | there is something in the field |
| no field for an account or a password that can be seen, also when there is one for a code or for a search | there is no such field; the person is told to choose a way to verify that uses a password |
| an account with a password field for a code or a new password, only a field for an e-mail address, or a password without an account that is not marked `current-password` | it is not clear that this is a login |

##### Example: other forms beside the login

| Beside the login the page has | Filled in |
| ----------------------------- | --------- |
| a form that asks for an account only, as for a forgotten password | the login only |
| a form for signing up, or one with an account and a code | the login only |
| a form for an e-mail address | the login only |
| a form with an account that is sent with GET, to another site or to an address that cannot be read | the login only |

##### Example: a page without a form

- **GIVEN** a page whose fields belong to no form: 帳號, the way to verify, a password marked `autocomplete="off"` and a code that are not shown yet, and a form of another way to sign in that is not shown
- **WHEN** the button is pressed, the other fields are shown, and the button is pressed again
- **THEN** the account is filled in first and both the second time, the code and the other form stay empty, nothing is sent, and each confirmation says that the page does not state where the fields are sent

##### Example: a page that asks browsers not to fill it in

| Marked `autocomplete="off"` | Filled in |
| --------------------------- | --------- |
| the form | both |
| the account and the password | both |

##### Example: names that a form uses itself

| The form | Has fields named | Result |
| -------- | ---------------- | ------ |
| is sent to another site, or with GET | `loose`, `action` or `method` | not filled in: it is not sent back to this site in a safe way |
| is sent to this site with POST | `loose`, `action`, `method`, `target` and `elements` | both filled in, and the confirmation does not say that the destination is unknown |

##### Example: buttons that send the login nowhere else

| Button of the login | Filled in |
| ------------------- | --------- |
| closes a dialog (`formmethod="dialog"`) | both |
| of the type `button`, whatever else it says | both |
| `formtarget` is `_top` or `_SELF` | both |

##### Example: the button is pressed again

- **GIVEN** a login, and a form for a forgotten password beside it
- **WHEN** the button is pressed twice
- **THEN** the login is filled in, the second time nothing is, and the form for the forgotten password stays empty

##### Example: a page that asks for the password later

- **GIVEN** a form with a field that says 帳號, a choice of the way to verify, and a password field that is not shown yet
- **WHEN** the button is pressed, the password field is shown, and the button is pressed again
- **THEN** the account is filled in first, both are filled in the second time, and the form was not sent

#### Scenario: Another account is typed already

- **WHEN** the field for the account holds another account than the one of the keychain
- **THEN** nothing is filled in, and the window says so

---
### Requirement: The keychain decides whether the login may be read

Before the login is read the window SHALL ask che-keychain whether it is there. When it is missing, or when that tool cannot be used, nothing SHALL be read. When the tool cannot confirm that the item is its own alone, as after the person chose 永遠允許 for Che VPN, the window SHALL read the item and go by the answer of the keychain. The window SHALL NOT change who may read it. The dialog in which the person allows the automatic sign-in SHALL say that macOS asks again at every connection unless they choose 永遠允許.

#### Scenario: The keychain is asked for the login

- **WHEN** the login is about to be filled in
- **THEN** it is read or not as in the Example, and the window says why not

##### Example: what it says

| che-keychain says | The keychain answers | Result |
| ----------------- | -------------------- | ------ |
| there, and its own alone | the item | filled in |
| cannot be confirmed as its own alone | the item | filled in |
| either of these | the person refuses | cancelled |
| either of these | no such item | nothing is stored |
| either of these | anything else, or an empty item | the keychain cannot be read |
| not there | not asked | nothing is stored |
| only one of the two, or the tool cannot be used | not asked | the keychain cannot be read |
