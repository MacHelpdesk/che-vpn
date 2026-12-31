## ADDED Requirements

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
