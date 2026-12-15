## MODIFIED Requirements

### Requirement: An end-of-session frame that has arrived wins over a transport error of the sender

While data is being transferred, when sending fails with a transport error (the connection was closed or the transport failed) before the reader has finished, Che VPN SHALL wait for the reader until a deadline: the waiting time, 500 milliseconds unless the caller of the transfer gives another, counted once from the moment the sending side of the transfer caught the error. The reader SHALL record the moment it raises an error. When the reader raises the session-ended error no later than the deadline, the transfer SHALL fail with the session-ended error and its parsed error type, whenever that result is picked up. In every other case, including a session-ended error raised after the deadline, the transfer SHALL fail with the transport error that came first, and it SHALL do so no earlier than the deadline unless the reader fails first with another error or the transfer is cancelled. An error of the sender that is not a transport error SHALL be reported at once, and so SHALL an error of the reader that comes first: when the reader itself meets the closed connection, there is nothing to wait for.

Known limitations: nothing in this requirement has been tested against a real gateway, so whether the network layer still delivers a frame that had arrived once a send has failed is not known. When the connection is reset in a way that discards the frame, the reader cannot read it and the transport error is reported. The moment the sending side catches its error is later than the moment the send failed in the transport by the time the task takes to resume. When the reader fails with another error just before the sender but the sender's failure is seen first, the transport error of the sender is reported, at once.

#### Scenario: The gateway sends an end-of-session frame and closes the connection

- **WHEN** sending fails with a transport error and an end-of-session frame arrives within the waiting time
- **THEN** the transfer fails with the session-ended error carrying the parsed error type

##### Example: send failure followed by an end-of-session frame

The transfer runs with a waiting time of 1000 ms. Times are counted from the failed send.

| Send fails with | Arrives afterwards | The transfer fails with |
| --------------- | ------------------ | ----------------------- |
| connection closed | `errorType=8 errorString=x\n` after 100 ms | session ended, error type 8 |
| transport failure | `errorType=6 errorString=x\n` after 100 ms | session ended, error type 6 |
| connection closed | nothing | connection closed |
| transport failure | nothing | transport failure |
| connection closed | a frame of an unsupported type after 100 ms | connection closed |
| connection closed | `errorType=8 errorString=x\n` after 1300 ms | connection closed |
| connection closed | nothing; the transfer is cancelled after 100 ms | connection closed, less than 700 ms after the failed send |

#### Scenario: An error that is not a transport error of the sender

- **WHEN** the sender fails with an error that is not a transport error, or the reader itself fails first
- **THEN** the transfer fails with that error without waiting

##### Example: errors reported without waiting

| What fails first | The transfer fails with | Waiting time |
| ---------------- | ----------------------- | ------------ |
| the sender, with a configuration error | configuration error | none: with a waiting time of 1000 ms the result is there in less than 700 ms |
| the reader, with a closed connection | connection closed | none: with a waiting time of 1000 ms the result is there less than 700 ms after the connection closed |

#### Scenario: The reader raises the end of the session around the deadline

- **WHEN** the sending side has failed with a transport error and the reader has raised an error, or nothing
- **THEN** the transfer reports the error the Example gives for the moment the reader raised it

##### Example: decision after a send failure

The deadline is 500 ms after the moment the sending side caught its error.

| Error of the sender | The reader raises | The transfer reports |
| ------------------- | ----------------- | -------------------- |
| transport failure | session ended, error type 8, 100 ms after that moment | session ended, error type 8 |
| transport failure | session ended, error type 8, 500 ms after that moment | session ended, error type 8 |
| transport failure | session ended, error type 8, 501 ms after that moment | transport failure |
| connection closed | session ended, error type 8, 2000 ms after that moment | connection closed |
| transport failure | a malformed frame, 100 ms after that moment | transport failure |
| connection closed | nothing | connection closed |
