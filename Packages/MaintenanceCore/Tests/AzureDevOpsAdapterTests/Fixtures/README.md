# Fixtures

Answers of Azure DevOps, replayed through a stubbed `URLProtocol`. No test touches the network.

- `sign-in.html`: a short stand-in for the sign-in page that `dev.azure.com` is assumed to serve with status 203 when a
  request carries no valid credential (documented or assumed, not observed; the owner's placeholder run answered 302). It is written by hand, not recorded, and keeps only what the client
  reacts to: the status and an HTML body.

## Written from the reference, not recorded

The files below are written by hand from Microsoft's REST reference, version 7.1, as quoted in
`docs/AZURE-DEVOPS-REQUESTS.md`. They are NOT recorded answers of a real Azure DevOps organisation: no one has
checked that a real answer has these fields, these value spellings or this shape. They use invented names only
(`contoso`, `Fabrikam Shop`). They are replaced by recorded answers when the owner provides them.

- `connection-data.json`: `_apis/connectionData`. The place of the id (`authenticatedUser.id`) and the display
  name (`authenticatedUser.providerDisplayName`) is an unconfirmed assumption.
- `repositories.json`: `_apis/git/repositories`; one entry has no optional field, one is malformed.
- `pull-requests.json`: the list of a project; one entry is malformed, one has `labels`, one has no `labels`.
- `pull-request.json`: a single pull request with full description and labels (an unconfirmed assumption).
- `policy-evaluations.json`: the type id of the build validation is from the reference's sample; one record is
  malformed.
- `threads.json`: comment threads; one thread is malformed.
