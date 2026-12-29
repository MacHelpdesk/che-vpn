# sign-in-window Specification

## Purpose

How the sign-in window shows the web page of the VPN entry, and what it says about it.

## Requirements

### Requirement: The sign-in window shows the page as the site gives it, and says what it is

The sign-in window SHALL open with room for a sign-in page that is made for a wide window: 1280 by 880 points of content, less when the screen leaves less, and never less than 480 by 440. The person can make it larger or smaller.

The window SHALL say that the page is the web sign-in of the VPN entry, that Che VPN sets the tunnel up after it, and that Pulse Secure does not have to be opened. This line SHALL stay for as long as the page is shown, and go with it; what the window says about the remembered sign-in, about the AI and about what happens has a line of its own below it. The README SHALL say that Che VPN uses the protocol of Pulse without the Pulse Secure app.

Apart from the fields the person asks to fill in (see the capability keychain-fill), the window SHALL NOT change what the page shows. A label that the program of a gateway garbles stays as it is; the README SHALL say where it comes from.

No executable check: how a page of a real gateway looks in the window. The width was chosen by drawing one off screen at several sizes.

#### Scenario: The README is read

- **WHEN** a person reads the README
- **THEN** it says that Che VPN uses the protocol of Pulse without the Pulse Secure app, and where a garbled label of a sign-in page comes from

#### Scenario: The sign-in window opens

- **WHEN** the sign-in window opens
- **THEN** it has the size and the text of the Examples

##### Example: size of the sign-in window

| The screen leaves free | Content of the window |
| ---------------------- | --------------------- |
| 1920 by 1055 | 1280 by 880 |
| 1512 by 945 | 1280 by 877 |
| 1470 by 860 | 1280 by 792 |
| 1280 by 775 | 1240 by 707 |
| 300 by 200 | 480 by 440 |

##### Example: what the sign-in window says

| Sign-in | Says |
| ------- | ---- |
| remembered | what the page is, that the sign-in is remembered, and what not to give to the AI |
| not remembered | what the page is, that the window is private, and what not to give to the AI |
