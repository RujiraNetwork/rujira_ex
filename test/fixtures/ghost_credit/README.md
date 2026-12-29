# Ghost Credit answers from mainnet

Answers of the Ghost Credit registry
`thor1ekkt8wfls055t7f7yznj07j0s4mtndkq546swutzv2de7sfcxptq27duyt` on
`thorchain-1`, read at height 27,951,943 through a public gRPC node and stored
as the contract sent them. `manifest.json` names the query behind each file.

| File | Query |
| --- | --- |
| `config.json` | `{"config": {}}` |
| `account.json` | `{"account": "<address>"}`, an account with a debt |
| `account_empty.json` | `{"account": "<address>"}`, an account with nothing in it |
| `all_accounts_page.json` | `{"all_accounts": {"cursor": null, "limit": 25}}` |

No account on mainnet had stored liquidation messages at that height, so the
tests of those add them to `account.json` by hand.
