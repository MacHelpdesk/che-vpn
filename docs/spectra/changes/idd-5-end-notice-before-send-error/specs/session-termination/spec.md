## ADDED Requirements

### Requirement: An end-of-session frame that has arrived wins over a transport error of the sender

While data is being transferred, when sending fails with a transport error (the connection was closed or the transport failed) before the reader has finished, Che VPN SHALL wait up to 500 milliseconds for the reader. When the reader raises the session-ended error within that time, the transfer SHALL fail with the session-ended error and its parsed error type. In every other case the transfer SHALL fail with the transport error that came first. An error of the sender that is not a transport error SHALL be reported at once.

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
