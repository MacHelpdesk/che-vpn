## MODIFIED Requirements

### Requirement: The sign-in program uses only a tunnel program that takes its settings

The tunnel program SHALL answer `--check` with `che-vpn/` and the number of the form of the settings it takes, which is 6 since the settings say whether a connection leads outward. Before the person signs in, the sign-in program SHALL ask for that answer, and with any other one, or none within 10 seconds, or a program that has not ended by then, the connection SHALL fail with `helperUnavailable`.

The tunnel program can be replaced after that. Therefore the settings SHALL carry the number, in a form in which a program that knows only an earlier form finds no settings. The tunnel program SHALL refuse settings without its number, before it changes anything; the connection then fails with `configurationFailed`.

#### Scenario: The sign-in program looks for the tunnel program

- **WHEN** the tunnel program answers as the Example says
- **THEN** it is used or not as the Example says

##### Example: answers of a tunnel program

| Answer | Used |
| ------ | ---- |
| `che-vpn/6` | yes |
| `che-vpn/5` | no |
| an empty line | no |

#### Scenario: The tunnel program is given settings

- **WHEN** the tunnel program that answers `che-vpn/6` is given settings of the form of the Example
- **THEN** it takes or refuses them as the Example says

##### Example: forms of the settings

| Settings | Result |
| -------- | ------ |
| with the number 6 | taken |
| with the number 5 | refused |
| without a number, as `che-vpn/4` takes them | refused |
