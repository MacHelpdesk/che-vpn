## MODIFIED Requirements

### Requirement: A request that comes too early is answered

A client that opens with `initialize` and follows the protocol waits for the reply before it sends another request. When it does not wait, the server SHALL still answer each request that it receives while its input is open: with the result, or with an error that says why, which is `-32600` when the only thing wrong is that the handshake it needs is not done. A request SHALL NOT stay without an answer, unless the client cancels it. Which of the two answers comes is not promised.

#### Scenario: Requests are sent without waiting for initialize

- **WHEN** a client sends the messages of the Example in one piece, without waiting between them
- **THEN** every request in it is answered, and the answer to `initialize`, when it is sent, is a result

##### Example: requests that come early

| Messages, in the order they are sent | Requests that are answered |
| ------------------------------------ | -------------------------- |
| `initialize`, `notifications/initialized`, `tools/list` | both |
| `initialize`, `tools/list` | both |
| `tools/list`, `initialize` | both |
| `tools/list` | `tools/list` |
