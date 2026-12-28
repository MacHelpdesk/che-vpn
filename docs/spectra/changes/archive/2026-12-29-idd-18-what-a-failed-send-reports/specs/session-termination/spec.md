## MODIFIED Requirements

### Requirement: An end-of-session frame that has arrived wins over a transport error of the sender

While data is being transferred, when the sending side fails with a transport error (the connection was closed or the transport failed; the TLS transport of Che VPN reports a failed send as a transport failure in both cases) before the reader has finished, Che VPN SHALL wait for the reader. The wait SHALL end when the reader finishes, when the waiting time has passed since the moment the sending side caught the error, or when the transfer is cancelled, whichever comes first. The waiting time is 500 milliseconds unless the caller of the transfer gives another. When the caller asks for it, the transfer SHALL tell the caller that the wait has started, and the waiting time. The waiting time is counted from the failed send; it is not a promise of when the end of the session is reported.

The reader SHALL record an end-of-session frame it reads before it raises the session-ended error. When the wait is over and an end-of-session frame was recorded, the transfer SHALL fail with the session-ended error and its parsed error type, whichever of the reader and the timer finished first; no moments are compared. Otherwise the transfer SHALL fail with the transport error of the sender.

An error of the sender that is not one of those two transport errors SHALL be reported at once, and so SHALL an error of the reader that comes before any error of the sender: when the reader itself meets the closed connection, there is nothing to wait for.

Known limitations: nothing in this requirement has been tested against a real gateway, so whether the network layer still delivers a frame that had arrived once a send has failed is not known. When the connection is reset in a way that discards the frame, the reader cannot read it and the transport error is reported. A send failure that the stream reports as a timeout or as a certificate error is not one of the two transport errors and is reported at once. Measured on macOS 27 with a TLS server on the same computer, no way of closing the connection leads there: after a regular close, a close without the TLS notice, or a reset, a failed send is a transport failure, and after the TLS notice alone no send fails and the reader meets the end. The moment the sending side catches its error is later than the moment the send failed in the transport by the time the task takes to resume; no test tells the two apart. When the reader fails with another error just before the sender but the failure of the sender is seen first, the transport error of the sender is reported, at once. A session runs one transfer: the recorded frame is not cleared, and a resumed connection uses a new session.

#### Scenario: The gateway sends an end-of-session frame and closes the connection

- **WHEN** sending fails with a transport error and the reader reads an end-of-session frame before the wait is over
- **THEN** the transfer fails with the session-ended error carrying the parsed error type

##### Example: send failure followed by an end-of-session frame

The transfer runs with a waiting time of 1000 ms unless a row says otherwise. Frames arrive, and the transfer is cancelled, the stated time after the transfer has said that it is waiting.

| Send fails with | Arrives afterwards | The transfer fails with |
| --------------- | ------------------ | ----------------------- |
| connection closed | `errorType=8 errorString=x\n` after 100 ms | session ended, error type 8 |
| transport failure | `errorType=6 errorString=x\n` after 100 ms | session ended, error type 6 |
| connection closed | nothing | connection closed |
| transport failure | nothing | transport failure |
| transport failure | a frame of an unsupported type after 100 ms | transport failure |
| transport failure | the end of the connection after 100 ms | transport failure, less than 700 ms after the failed send |
| transport failure | `errorType=8 errorString=x\n` after 2000 ms | transport failure |
| transport failure | nothing; the transfer is cancelled after 100 ms | transport failure, less than 700 ms after the failed send |
| transport failure | nothing; no waiting time is given | transport failure, no earlier than 500 ms after the failed send; the caller is told 500 ms |

##### Example: a recorded frame and the end of the waiting time

- **GIVEN** a waiting time of 50 ms, a send that failed with a transport failure, and a reader that has recorded an end-of-session frame with the error type 8 and has not finished
- **WHEN** the waiting time is over
- **THEN** the transfer fails with session ended, error type 8

#### Scenario: An error that is not a transport error of the sender

- **WHEN** the sender fails with an error that is not a transport error, or the reader itself fails first
- **THEN** the transfer fails with that error without waiting

##### Example: errors reported without waiting

| What fails first | The transfer fails with | Waiting time |
| ---------------- | ----------------------- | ------------ |
| the sender, with a configuration error | configuration error | none: with a waiting time of 1000 ms the result is there in less than 700 ms |
| the reader, with a closed connection | connection closed | none: with a waiting time of 1000 ms the result is there less than 700 ms after the connection closed |
