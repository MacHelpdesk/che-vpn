## ADDED Requirements

### Requirement: A borrow after a failed attempt looks for another client first

A borrow of a connection whose last attempt failed SHALL measure the other clients and SHALL answer as the Example says. It SHALL NOT start the connection and SHALL NOT record a borrow.

#### Scenario: A connection that failed is borrowed

- **WHEN** a connection whose last attempt failed is borrowed
- **THEN** the reply is that of the Example

##### Example: borrowing after a failed attempt

| Other clients | Reply code | Error |
| ------------- | ---------- | ----- |
| a tunnel that leads to this entry | `other_client_connected` | no |
| a tunnel that carries everything, not known where it leads | `retry_required` | yes |
| none | `retry_required` | yes |
| not measured | `retry_required` | yes |
