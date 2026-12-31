# auto-login Specification

## Purpose

Auto login covers when the sign-in window fills in and sends a login without being asked each time: who can allow it, on which site, how often, and what stays with the person.

## Requirements

### Requirement: The sign-in window can send the login by itself where the person allowed it

The person SHALL be able to have the window fill in and send the login by itself on a site, by confirming the site in the dialog of the button 自動登入. It SHALL be off unless the person confirmed a site there, and no tool and no command SHALL switch it on.

From then on the window SHALL fill in the login of a page of an allowed site, under the rules of the capability keychain-fill, and SHALL press the button that signs in. A site is the scheme, the host and the port. The window SHALL press a button only when the password was filled in, no other field that can be typed in is empty, no required list is without a choice, and there is exactly one button that signs in; one has to scroll to counts as well. A button that says it is for something else, as for a forgotten password, to show the password or to cancel, SHALL NOT be pressed. Otherwise it SHALL fill in the login and leave the rest to the person. It SHALL NOT fill in a code or choose a way to verify.

By itself the window SHALL send at most one login for each site in a connection. Each time the person confirms the site again it SHALL send one more, also when an earlier one failed. That counts for this site and this connection only: a login that failed, in this connection or before, SHALL keep every other site paused for the whole connection. Before it sends one, that SHALL be recorded in the settings; the record SHALL be removed when the person is signed in, and when it is certain that nothing was sent. While the record of an earlier connection is there nothing SHALL be sent, and the window SHALL say so.

While the window asks whether to cancel, it SHALL do nothing by itself.

While the dialog is there the window SHALL do nothing by itself. When the person cancels it, or when nothing is sent after they confirmed, a pause SHALL stay as it was.

#### Scenario: The person allows it

- **WHEN** the person presses 自動登入 and confirms the site
- **THEN** the login is filled in and sent, the site is stored for that connection, and the next one asks nobody; when the person cancels, nothing is read or stored

#### Scenario: A login is sent by itself

- **WHEN** a page of an allowed site has a login that can be filled in
- **THEN** it is filled in, and sent when the Example says so; on another site or port nothing is read

##### Example: which button is pressed

| The login has | Pressed |
| ------------- | ------- |
| one button that sends the form and says nothing about another purpose | that one |
| one that says 登入 and one for a forgotten password | the first |
| a button that does not send the form and does not say 登入, and one that sends it | the second |
| 登入 as a button of a program, and one that sends the form for a forgotten password | the first |
| two that say 登入, of which one sends the form | the one that sends it |
| a button of a program that mentions 登入 in another way than a help or show button, and one that sends the form and says nothing | none |
| 使用者登入 | that one |
| two that say they sign in, as 使用者登入 and 管理者登入, or two that say nothing | none |
| only a button to cancel or for a forgotten password, no button, or one that cannot be seen | none |
| an empty field for a code, another empty field or text, also further down, or a required list without a choice | none |
| a list to choose from or a check box | the one button |
| fields that belong to no form, and one button that says 登入 | that one |

#### Scenario: A login did not lead to a sign-in

- **WHEN** a login was sent, and the site asks again or the connection ends before the person is signed in
- **THEN** nothing is sent again, in this connection and in the next, by itself until the person has signed in once; after the person presses 自動登入 and confirms the site, one more is sent

#### Scenario: A page asks for the login in parts

- **WHEN** only a field for the account can be seen
- **THEN** the account is filled in once and nothing is sent; when the field for the password is there, the login is filled in and sent

#### Scenario: The login cannot be filled in

- **WHEN** the keychain has no login or cannot be read, the person refuses it, or another account is typed already
- **THEN** the window says so once, does nothing more by itself in this connection until the person presses 自動登入, and nothing keeps the next one from it that did not before; about a page that cannot be filled in it says once why

---
### Requirement: The choice to sign in by itself is stored with the connection

The settings SHALL hold the allowed sites of a connection, at most four. When one more is confirmed, the one that was confirmed first SHALL be dropped. What this version cannot read there SHALL be read as no choice. `che-vpn autologin <id>` SHALL print `on`, `paused` or `off`, and with `off` SHALL remove the choice. Clearing the sign-in of a connection SHALL remove it as well. The status of a connection SHALL have the key `auto_login` with `on` or `paused` when there is a choice, and SHALL NOT name a site.

#### Scenario: The choice is stored

- **WHEN** the settings are read
- **THEN** the choice counts as the Example says

##### Example: what is read as no choice

| Stored | Counts |
| ------ | ------ |
| one to four sites, each `https`, a host and a port or none | yes |
| no site, five sites, a site with `http`, with a path or with a user | no |
| a text, `true` or `null` in place of the choice | no |

---
### Requirement: A connection that an AI tool asked for waits for the person

When the person did not ask for a connection in a terminal, the sign-in program SHALL ask with 允許這次連線 before it contacts the gateway or loads the sign-in page, for every connection, whether it signs in by itself or not. The question SHALL name the gateway and say that the person did not ask for this in a terminal. Return SHALL NOT allow it, because the question comes to the front while the person may be typing. When the person cancels, the failure SHALL be `loginCancelled`. While it waits, the status SHALL say that the person has to allow the connection on this Mac.

This tells the usual cases apart. It is not a barrier: a program of the same account can pretend to be a terminal.

#### Scenario: A connection starts

- **WHEN** a connection was asked for as the Example says
- **THEN** the question is shown or not, and the gateway is contacted or not, as the Example says

##### Example: who has to allow it

| Asked with | The person | Question | The gateway is contacted |
| ---------- | ---------- | -------- | ------------------------ |
| `che-vpn connect`, `reconnect` or `borrow` in a terminal | | no | yes |
| the same without a terminal, or a tool of the server | allows it | yes | after the answer |
| the same without a terminal, or a tool of the server | cancels | yes | no |

---
### Requirement: One button signs in, and only where it is needed

The sign-in window SHALL have one button for the stored login: 自動登入. It SHALL be shown only when the login of the connection is stored in the keychain, the page has a login that can be filled in or one about which the window can say why it cannot, and the login is not left to the window: the site is not confirmed yet, or it was paused or stopped. Whether the login is stored SHALL be found out without reading it.

When the person presses it, the window SHALL show the gateway, the site and what follows, and do nothing before the person confirms. The dialog SHALL say that the login is filled in and sent now and from then on without being asked, that a code stays with the person, that it pauses after a login that failed, when the site is another one than the gateway, and when the page does not state where the login is sent. Return SHALL NOT confirm it. Once confirmed, the site SHALL be stored, and the login SHALL be filled in and sent under the rules for a login that the window sends by itself. When the site cannot be stored, nothing SHALL be filled in.

#### Scenario: A page is shown

- **WHEN** the window shows a page
- **THEN** the button is there or not, as the Example says

##### Example: when the button is there

| The page and the connection | Button |
| --------------------------- | ------ |
| a login, on a site that is not confirmed | yes |
| the same, and no login is stored | no |
| no login, as when a code is asked for | no |
| a login, on a confirmed site | no |
| a login, on a confirmed site, after one was sent and the site asks again | yes |
| the site begins again with the account after the login was sent | yes |
| the account beside a field for a code, before the site had a login | yes |
| after the site had a login, the account is still there or is beside a field for a code | no |
| the login failed and the page keeps the password in its field | no, until the field is empty |
| a login, on a confirmed site, in the connection after one that failed | yes |
| a login, on a confirmed site, after the keychain could not be read | yes |
