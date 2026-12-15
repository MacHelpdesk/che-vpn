## MODIFIED Requirements

### Requirement: An end-of-session frame that has arrived wins over a transport error of the sender

While data is being transferred, when sending fails with a transport error (the connection was closed or the transport failed) before the reader has finished, Che VPN SHALL wait for the reader until 500 milliseconds after the moment the send failed. When the session-ended error that the reader raises is picked up by that deadline, the transfer SHALL fail with the session-ended error and its parsed error type. In every other case, including an end-of-session frame that arrives after the deadline, the transfer SHALL fail with the transport error that came first, and it SHALL do so no earlier than the deadline unless the reader fails first with another error. An error of the sender that is not a transport error SHALL be reported at once, and so SHALL an error of the reader that comes first: when the reader itself meets the closed connection, there is nothing to wait for.

Known limitation: when the connection is reset in a way that discards the frame that had arrived, the reader cannot read it and the transport error is reported. This behaviour has not been tested against a real gateway.

#### Scenario: The gateway sends an end-of-session frame and closes the connection

- **WHEN** sending fails with a transport error and an end-of-session frame arrives within the waiting time
- **THEN** the transfer fails with the session-ended error carrying the parsed error type

##### Example: send failure followed by an end-of-session frame

| Send fails with | Arrives afterwards | The transfer fails with |
| --------------- | ------------------ | ----------------------- |
| connection closed | `errorType=8 errorString=x\n` after 100 ms | session ended, error type 8 |
| transport failure | `errorType=6 errorString=x\n` after 100 ms | session ended, error type 6 |
| connection closed | nothing | connection closed |
| transport failure | nothing | transport failure |
| connection closed | a frame of an unsupported type after 100 ms | connection closed |
| connection closed | `errorType=8 errorString=x\n` after 700 ms | connection closed |

#### Scenario: An error that is not a transport error of the sender

- **WHEN** the sender fails with an error that is not a transport error, or the reader itself fails first
- **THEN** the transfer fails with that error without waiting

##### Example: errors reported without waiting

| What fails first | The transfer fails with | Waiting time |
| ---------------- | ----------------------- | ------------ |
| the sender, with a configuration error | configuration error | none: the result is there in less than 400 ms |
| the reader, with a closed connection | connection closed | none: the result is there less than 400 ms after the connection closed |
