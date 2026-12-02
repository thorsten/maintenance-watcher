# Fixtures

Answers of Azure DevOps, replayed through a stubbed `URLProtocol`. No test touches the network.

- `sign-in.html`: a short stand-in for the sign-in page that `dev.azure.com` serves with status 203 when a
  request carries no valid credential. It is written by hand, not recorded, and keeps only what the client
  reacts to: the status and an HTML body.
