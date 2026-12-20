# barn agent instructions

`barn` manages Joe Navetta's homelab, hosted on his home servers, with some
configuration in Cloudflare.

## Approach

- Prefer Terraform for provisioning and configuration. Use scripts where
  Terraform is unsuitable or insufficient.
- Aim for repeatable, automated setup. Avoid manual configuration steps
  whenever practical; document any unavoidable manual work.
- Keep Terraform directly runnable in each stack without a required wrapper.
- Follow the existing repository layout and conventions. Keep service setup
  and configuration assets under `config/`.
- Read relevant repository documentation and any associated GitHub issue
  before making changes. Distinguish planned work from deployed behavior.
- Ask Joe before changing an established design. Handle routine implementation
  choices independently within the agreed scope.

## Working agreements

- Joe handles git commits, PR review, merges, and infrastructure applies
  unless he explicitly delegates them.
- Keep each piece of work focused, usually with one associated issue and PR.
- Run checks appropriate to the change. Report what passed, what could not
  run, and any remaining action for Joe.
- Update affected documentation when behavior or procedures change.
- Treat code merged, changes applied, and behavior verified as separate
  milestones. Keep deployment work open until verification is complete.
- Leave the retired `home-infra` repository untouched.

## Secrets

- Use the 1Password vault `barn` for managed credentials.
- Name items `<system>.[<instance>.]<access>.<name>`, starting with the system
  being accessed. Follow the naming and access conventions in `bin/README.md`.
- Joe creates and rotates credentials unless he explicitly delegates that work.
- Never include secret values, tokens, private keys, Terraform state, or saved
  plans in committed files, issues, PRs, or responses.

## Communication

- Lead with the outcome and keep responses concise.
- State assumptions and unknowns. Recommend an option when a decision is needed.
- Finish with the result, relevant checks, and any remaining work.
