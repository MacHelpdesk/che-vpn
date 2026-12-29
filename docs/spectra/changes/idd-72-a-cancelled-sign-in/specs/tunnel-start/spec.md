## ADDED Requirements

### Requirement: A sign-in that the person cancels is said to be cancelled

Until the person has signed in, cancelling with the button or the menu, or closing the window, SHALL ask once whether to cancel, with going on as the default answer. Going on SHALL change nothing. When the person cancels, quits the sign-in program, or declines the question about remembering the sign-in, the connection SHALL fail with `loginCancelled`, whose next action is `retry`, and no failure dialog SHALL be shown. A disconnect that a client or the terminal asks for is not a cancelled sign-in: the connection is then disconnected, without a failure and without a question.

#### Scenario: The person ends the sign-in

- **WHEN** the person does what the Example says before the sign-in is finished
- **THEN** the question is shown and the connection ends as the Example says

##### Example: what the person does

| The person | Question | Answer | Connection |
| ---------- | -------- | ------ | ---------- |
| cancels, with the button or the menu | 要取消這次登入嗎？ | go on | goes on |
| cancels, with the button or the menu | 要取消這次登入嗎？ | cancel | failed, `loginCancelled` |
| closes the window | 要取消這次登入嗎？ | go on | goes on |
| closes the window | 要取消這次登入嗎？ | cancel | failed, `loginCancelled` |
| quits the program | none | | failed, `loginCancelled` |
| cancels at the question about remembering the sign-in | none | | failed, `loginCancelled` |
