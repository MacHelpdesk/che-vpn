## 1. Behaviour

- [x] 1.1 A recorded frame counts when the time is over first, and the shipped waiting time is 500 ms; test with the marker `spectra-scenario: session-termination / The gateway sends an end-of-session frame and closes the connection / a recorded frame and the end of the waiting time`. Requirement: An end-of-session frame that has arrived wins over a transport error of the sender.
- [x] 1.2 README and changelog agree with the program; verification: content review.
- [x] 1.3 `make test` passes; verification: its exit status is 0.
