# What the app is made of

Written by `codegen generate` from the declarations in `engine/contract/src/`; a change made here is lost.

The app has 32 services with 87 operations and 2 tools, 31 tables, 14 privileges, 4 roles that it brings, and 71 environment variables.

- **Service:** one part of what the app can do. People, agents and controllers call its operations over the API. Agents can also call its tools.
- **Module:** the folder of code a service is in.
- **Table:** what the app keeps of one kind, each thing in a row of its own. What belongs to an organisation, only that organisation reaches.
- **Privilege:** the right to do one thing. People and agents have it through their role; an agent can also be given one by itself.
- **Sponsor:** a person in the organisation who is accountable for an agent.
- **External agent:** one that a person connects from outside, such as their own Claude Code. It can only call tools, none of the operations.
- **Controller:** the program that runs an organisation's agents on a machine.
- **Session:** one agent at work on one task, on such a machine.

## Services and their operations

- **When they are allowed:** what a caller needs before anything is done. Some operations then ask for more, depending on the request: nobody gives anybody more rights than they have themselves.
- **A recent sign-in:** whoever relies on a sensitive privilege must have signed in within the last 24 hours, unless the operation says otherwise. For an agent in a session the person who started it counts. External agents, and agents with a key of their own, never sign in and are exempt.
- **What is theirs:** the pictures of their organisation count as theirs too.
- **Managing an agent:** its sponsors do, and the agent that created it.
- **How it saves:** at once, the change together with its entry in the audit log; or in three steps, when the sign-in service or an outside system makes the change, with one entry before it and one after it, so that a repeat can finish what was interrupted.

Of the addresses under `/api/auth/*`, where the sign-in library answers, only those of our own operations are listed.

### `users`

Invites people, gives them roles, removes them, and hands over or erases a person's own data.

- Module: `auth`
- Tables: `auth.removals`, `auth.keys`, `auth.agent_connections`, `auth.agent_sponsors`, `auth.account_closings`, `auth.exports`, `auth.app_limits`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `users.list` | Lists the people of the organisation with their roles. | People, Agents | With “Read content” (`content.read`) | Changes nothing | `GET /api/v1/users` |
| `users.list_invitations` | Lists the invitations that are still open. | People, Agents | With “Read content” (`content.read`) | Changes nothing | `GET /api/v1/users/invitations` |
| `users.invite` | Invites somebody by email with a role, or sends an open invitation once more. | People, Agents | With “Manage people and teams” (`people.manage`) | In three steps | `POST /api/v1/users/invite` |
| `users.cancel_invitation` | Withdraws an invitation that is still open. | People, Agents | With “Manage people and teams” (`people.manage`) | In three steps | `POST /api/v1/users/cancel_invitation` |
| `users.set_role` | Gives a person another role; the last owner keeps theirs. | People, Agents | With “Manage people and teams” (`people.manage`) | In three steps | `POST /api/v1/users/{id}/set_role` |
| `users.remove` | Removes a person, who comes back only by a new invitation or the staff directory. | People, Agents | With “Manage people and teams” (`people.manage`) | In three steps | `POST /api/v1/users/{id}/remove` |
| `users.export_data` | Prepares a download of the caller's own data. | People | Without a privilege, for what is theirs, after a recent sign-in | At once | `POST /api/v1/users/export_data` |
| `users.erase_personal_data` | Mails the caller a link that deletes their account; an only owner is refused. | People | Without a privilege, for what is theirs, after a recent sign-in | At once | `POST /api/auth/delete-user` |

### `roles`

Makes the roles an organisation adds to the app's own, and gives tools to a role.

- Module: `auth`
- Tables: `auth.app_roles`, `auth.sensitive_privileges`, `auth.tool_grants`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `roles.list` | Lists the app's roles and the organisation's own, with their privileges. | People, Agents | With “Read content” (`content.read`) | Changes nothing | `GET /api/v1/roles` |
| `roles.create` | Makes a role from privileges the caller has. | People, Agents | With “Make roles” (`roles.manage`) | In three steps | `POST /api/v1/roles` |
| `roles.update` | Changes the privileges of a role for everybody who holds it. | People, Agents | With “Make roles” (`roles.manage`) | In three steps | `PATCH /api/v1/roles/{id}` |
| `roles.rename` | Renames a role; whoever holds it or is invited to it keeps it. | People, Agents | With “Make roles” (`roles.manage`) | In three steps | `POST /api/v1/roles/{id}/rename` |
| `roles.delete` | Deletes a role that nobody holds or is invited to. | People, Agents | With “Make roles” (`roles.manage`) | In three steps | `DELETE /api/v1/roles/{id}` |
| `roles.set_tool` | Gives a tool to every agent that holds the role, or takes it away. | People, Agents | With “Make roles” (`roles.manage`) | At once | `POST /api/v1/roles/{id}/set_tool` |

### `tool_grants`

Says which agent or role has which tool, and gives or takes one agent's tools.

- Module: `auth`
- Tables: `auth.tool_grants`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `tool_grants.list` | Lists which agent or role has which tool, and who gave it. | People, Agents | With “Read content” (`content.read`) | Changes nothing | `GET /api/v1/tool_grants` |
| `tool_grants.set` | Gives one agent a tool that the caller can use too, or takes it away. | People, Agents | If they manage the agent, or with “Manage all agents” (`agents.manage`) | At once | `POST /api/v1/tool_grants/set` |

### `agents`

Adds agents, sets what each may do and who sponsors it, suspends and removes them.

- Module: `auth`
- Tables: `auth.agents`, `auth.agent_places`, `auth.agent_sponsors`, `auth.agent_privileges`, `auth.agent_restrictions`, `auth.agent_suspensions`, `auth.agent_connections`, `auth.keys`, `auth.tool_grants`
- Tools: `self_read`, `agents_create`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `agents.list` | Lists the agents with their roles, sponsors and parents, and what suspends them. | People, Agents | With “Read content” (`content.read`) | Changes nothing | `GET /api/v1/agents` |
| `agents.get` | Shows one agent: its role, sponsors and parent, what it may do and what suspends it. | People, Agents | With “Read content” (`content.read`) | Changes nothing | `GET /api/v1/agents/{id}` |
| `agents.add` | Adds an agent, makes the caller its sponsor and shows its first key once. | People | With “Add agents” (`agents.add`) | In three steps | `POST /api/v1/agents/add` |
| `agents.add_to_org` | Brings an agent the caller sponsors in another organisation into this one too. | People | With “Add agents” (`agents.add`) | In three steps | `POST /api/v1/agents/{id}/add_to_org` |
| `agents.create_child` | Creates an agent below the caller, with the same sponsors, and shows its key once. | Agents | With “Add agents” (`agents.add`) | In three steps | `POST /api/v1/agents/create_child` |
| `agents.set_role` | Gives an agent another role, but never that of an owner. | People, Agents | If they manage the agent, or with “Manage all agents” (`agents.manage`) | In three steps | `POST /api/v1/agents/{id}/set_role` |
| `agents.remove` | Takes an agent out of the organisation; every agent below it is refused too. | People, Agents | If they manage the agent, or with “Manage all agents” (`agents.manage`) | In three steps | `POST /api/v1/agents/{id}/remove` |
| `agents.suspend` | Refuses an agent, and every agent below it, until the suspension is lifted. | People, Agents | If they manage the agent, or with “Manage all agents” (`agents.manage`), also without a recent sign-in | At once | `POST /api/v1/agents/{id}/suspend` |
| `agents.resume` | Lifts a suspension, never the stop's; what a manager of all agents set, only such a manager lifts. | People, Agents | If they manage the agent, or with “Manage all agents” (`agents.manage`) | At once | `POST /api/v1/agents/{id}/resume` |
| `agents.set_child_rules` | Says whether an agent can create others, how many levels deep, and the most they get. | People, Agents | If they manage the agent, or with “Manage all agents” (`agents.manage`) | At once | `POST /api/v1/agents/{id}/set_child_rules` |
| `agents.set_privilege` | Gives an agent one privilege beyond its role, or takes it back. | People, Agents | If they manage the agent, or with “Manage all agents” (`agents.manage`) | At once | `POST /api/v1/agents/{id}/set_privilege` |
| `agents.restrict` | Takes tools or privileges away from an agent, whatever else gives them to it. | People, Agents | If they manage the agent, or with “Manage all agents” (`agents.manage`) | At once | `POST /api/v1/agents/{id}/restrict` |
| `agents.lift_restriction` | Gives back tools or privileges; what a manager of all agents took, only such a person gives back. | People, Agents | If they manage the agent, or with “Manage all agents” (`agents.manage`) | At once | `POST /api/v1/agents/{id}/lift_restriction` |
| `agents.ask_sponsor` | Asks a person to become a sponsor of an agent, which counts once they accept. | People, Agents | If they manage the agent, or with “Manage all agents” (`agents.manage`) | At once | `POST /api/v1/agents/{id}/ask_sponsor` |
| `agents.take_over` | Puts the caller in the place of the person behind a child agent, once that person has left. | People | If they manage the agent, or with “Manage all agents” (`agents.manage`) | At once | `POST /api/v1/agents/{id}/take_over` |
| `agents.accept` | Makes the caller a sponsor of an agent, once they were asked. | People | Without a privilege, for what is theirs | At once | `POST /api/v1/agents/{id}/accept` |
| `agents.step_back` | Ends the caller's sponsorship of an agent, or turns down the request for it. | People | Without a privilege, for what is theirs | At once | `POST /api/v1/agents/{id}/step_back` |

### `agent_keys`

Makes and ends the keys with which agents call the app.

- Module: `auth`
- Tables: `auth.keys`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `agent_keys.list` | Lists the keys of an agent, but never a key itself. | People, Agents | If they manage the agent, or with “Manage all agents” (`agents.manage`) | Changes nothing | `GET /api/v1/agent_keys` |
| `agent_keys.issue` | Makes a key with which an agent calls the app, and shows it once. | People, Agents | If they manage the agent, or with “Manage all agents” (`agents.manage`) | In three steps | `POST /api/v1/agent_keys/issue` |
| `agent_keys.revoke` | Ends a key of an agent; the next call with it is refused. | People, Agents | If they manage the agent, or with “Manage all agents” (`agents.manage`) | At once | `POST /api/v1/agent_keys/{id}/revoke` |

### `runtime_connection_keys`

Makes and ends the keys of controllers, the programs that run agents on a machine.

- Module: `auth`
- Tables: `auth.keys`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `runtime_connection_keys.list` | Lists the keys of the organisation's controllers, but never a key itself. | People, Agents | With “Manage controllers” (`controllers.manage`) | Changes nothing | `GET /api/v1/runtime_connection_keys` |
| `runtime_connection_keys.issue` | Makes the key with which a controller connects, and shows it once. | People, Agents | With “Manage controllers” (`controllers.manage`) | In three steps | `POST /api/v1/runtime_connection_keys/issue` |
| `runtime_connection_keys.revoke` | Ends the key of a controller, which is refused from then on. | People, Agents | With “Manage controllers” (`controllers.manage`) | At once | `POST /api/v1/runtime_connection_keys/{id}/revoke` |

### `oauth_connections`

Lets a person connect an external agent, such as their own Claude Code, and withdraw it.

- Module: `auth`
- Tables: `auth.agent_connections`, `auth.products`, `auth.agents`, `auth.agent_places`, `auth.agent_sponsors`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `oauth_connections.list` | Lists the external agents the caller connected. | People | Without a privilege, for what is theirs | Changes nothing | `GET /api/v1/oauth_connections` |
| `oauth_connections.allow` | Lets an external agent act as a new agent or as one the caller sponsors. | People | Without a privilege, for what is theirs | In three steps | `POST /api/auth/oauth_connections/allow` |
| `oauth_connections.withdraw` | Ends a connection the caller allowed; the external agent's next call is refused. | People | Without a privilege, for what is theirs | At once | `POST /api/v1/oauth_connections/{id}/withdraw` |

### `company_sign_ins`

Connects the sign-in a company runs for its own people to its organisation.

- Module: `auth`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `company_sign_ins.list` | Lists the company sign-ins of the organisation. | People, Agents | With “Company sign-in and directory” (`company_sign_ins.manage`) | Changes nothing | `GET /api/v1/company_sign_ins` |
| `company_sign_ins.create` | Connects a company's sign-in, which nobody can use before its domain is proven. | People, Agents | With “Company sign-in and directory” (`company_sign_ins.manage`) | In three steps | `POST /api/v1/company_sign_ins` |
| `company_sign_ins.update` | Changes the settings of a company sign-in. | People, Agents | With “Company sign-in and directory” (`company_sign_ins.manage`) | In three steps | `PATCH /api/v1/company_sign_ins/{id}` |
| `company_sign_ins.verify_domain` | Checks that the internet domain is the company's, which opens its sign-in. | People, Agents | With “Company sign-in and directory” (`company_sign_ins.manage`) | In three steps | `POST /api/v1/company_sign_ins/{id}/verify_domain` |
| `company_sign_ins.delete` | Removes a company sign-in from the organisation. | People, Agents | With “Company sign-in and directory” (`company_sign_ins.manage`) | In three steps | `DELETE /api/v1/company_sign_ins/{id}` |
| `company_sign_ins.connect` | Joins the caller's existing account to the sign-in of their company. | People | Without a privilege, for what is theirs | In three steps | `POST /api/auth/company_sign_ins/connect` |

### `directories`

Connects a company's staff directory, which adds people to its organisation and removes them.

- Module: `auth`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `directories.list` | Lists the staff directories of the organisation. | People, Agents | With “Company sign-in and directory” (`company_sign_ins.manage`) | Changes nothing | `GET /api/v1/directories` |
| `directories.create` | Connects a staff directory and shows once the secret it calls with. | People, Agents | With “Company sign-in and directory” (`company_sign_ins.manage`) | In three steps | `POST /api/v1/directories` |
| `directories.delete` | Disconnects a staff directory from the organisation. | People, Agents | With “Company sign-in and directory” (`company_sign_ins.manage`) | In three steps | `DELETE /api/v1/directories/{id}` |

### `orgs`

Shows and changes an organisation, stops all its agents, hands over its data and deletes it.

- Module: `auth`
- Tables: `auth.org_stops`, `auth.org_closings`, `auth.agent_suspensions`, `auth.agent_connections`, `auth.keys`, `auth.exports`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `orgs.get` | Shows the organisation and a stop in force; of a closed one only its name and that it is closed. | People, Agents | With “Read content” (`content.read`) | Changes nothing | `GET /api/v1/orgs` |
| `orgs.update` | Changes the organisation's name, or whether it requires a second factor. | People, Agents | With “Organisation settings” (`orgs.update`) | In three steps | `PATCH /api/v1/orgs` |
| `orgs.stop` | Refuses every agent at once, ends their sessions and withdraws external connections. | People, Agents | With “Stop all agents and lift that” (`orgs.stop`), also without a recent sign-in | At once | `POST /api/v1/orgs/stop` |
| `orgs.lift_stop` | Lifts the stop of all agents; none of them starts again by itself. | People | With “Stop all agents and lift that” (`orgs.stop`) | At once | `POST /api/v1/orgs/lift_stop` |
| `orgs.resume_agents` | Lets one agent, or all, work again that the stop halted. | People | With “Stop all agents and lift that” (`orgs.stop`) | At once | `POST /api/v1/orgs/resume_agents` |
| `orgs.request_export` | Prepares a download of the organisation's data. | People, Agents | With “Download the organisation's data” (`orgs.export`) | At once | `POST /api/v1/orgs/request_export` |
| `orgs.request_deletion` | Closes the organisation at once and erases it after 14 days. | People, Agents | With “Delete the organisation and undo that” (`orgs.delete`) | In three steps | `POST /api/v1/orgs/request_deletion` |
| `orgs.undo_deletion` | Opens a closed organisation again, without its paid plan, before it is erased. | People, Agents | With “Delete the organisation and undo that” (`orgs.delete`) | At once | `POST /api/v1/orgs/undo_deletion` |

### `exports`

Hands a finished download to whoever asked for it.

- Module: `auth`
- Tables: `auth.exports`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `exports.list` | Lists the downloads the caller asked for. | People, Agents | Without a privilege, for what is theirs | Changes nothing | `GET /api/v1/exports` |
| `exports.download` | Opens a download the caller asked for, within 24 hours after it is ready. | People, Agents | Without a privilege, for what is theirs, after a recent sign-in | Changes nothing | `GET /api/v1/exports/{id}/download` |

### `mcp_addresses`

Tells a program where to sign in before it uses an organisation's tools.

- Module: `mcp`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `mcp_addresses.describe` | Names the sign-in service to a program that asks at an organisation's MCP address. | Everybody | Always | Changes nothing | `GET /.well-known/oauth-protected-resource/mcp/o/{id}` |

### `audit_entries`

Shows who did what, for whom and with which credential.

- Module: `audit`
- Tables: `audit.entries`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `audit_entries.list` | Lists what people, agents, controllers, the operator and the app did in the organisation. | People, Agents | With “Read content” (`content.read`) | Changes nothing | `GET /api/v1/audit_entries` |
| `audit_entries.list_own` | Lists the caller's sign-ins, failed ones too, and the changes to their account. | People | Without a privilege, for what is theirs | Changes nothing | `GET /api/v1/audit_entries/own` |

### `events`

Tells an open page at once that a list changed, so that it loads the list again.

- Module: `realtime`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `events.stream` | Says as it happens which lists of the organisation changed, but not what is in them. | People, Agents | With “Read content” (`content.read`) | Changes nothing | `GET /api/v1/events/stream` |

### `search`

Finds people, agents and entries of the audit log by the words somebody types.

- Module: `search`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `search.query` | Finds up to ten people, ten agents and ten log entries by the beginnings of words. | People, Agents | With “Read content” (`content.read`) | Changes nothing | `POST /api/v1/search/query` |

### `files`

Shows a stored picture to those who may see it.

- Module: `files`
- Tables: `files.files`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `files.get` | Delivers one picture; one the caller may not see counts as not found. | People, Agents | Without a privilege, for what is theirs | Changes nothing | `GET /api/v1/files/{id}` |

### `pictures`

Stores and removes a person's own picture.

- Module: `files`
- Tables: `files.files`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `pictures.set` | Sets the caller's picture, without hidden data such as where it was taken. | People | Without a privilege, for what is theirs | In three steps | `POST /api/v1/pictures/set` |
| `pictures.remove` | Removes the caller's picture. | People | Without a privilege, for what is theirs | In three steps | `POST /api/v1/pictures/remove` |

### `logos`

Stores and removes the logo of an organisation.

- Module: `files`
- Tables: `files.files`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `logos.set` | Sets the organisation's logo, which its members see. | People, Agents | With “Organisation settings” (`orgs.update`) | In three steps | `POST /api/v1/logos/set` |
| `logos.remove` | Removes the organisation's logo. | People, Agents | With “Organisation settings” (`orgs.update`) | In three steps | `POST /api/v1/logos/remove` |

### `subscriptions`

Lets an organisation choose a plan, try it, pay for it and cancel it.

- Module: `billing`
- Tables: `billing.plan_limits`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `subscriptions.get` | Shows the organisation's plan, its trial and how many people it is paid for. | People, Agents | With “Billing” (`billing.manage`) | Changes nothing | `GET /api/v1/subscriptions` |
| `subscriptions.start` | Opens the payment page for a plan, which counts once the payment provider confirms it. | People, Agents | With “Billing” (`billing.manage`) | In three steps | `POST /api/v1/subscriptions/start` |
| `subscriptions.cancel` | Cancels the plan, which runs until the paid time is over. | People, Agents | With “Billing” (`billing.manage`) | In three steps | `POST /api/v1/subscriptions/cancel` |
| `subscriptions.restore` | Takes a cancellation back while the paid time still runs. | People, Agents | With “Billing” (`billing.manage`) | In three steps | `POST /api/v1/subscriptions/restore` |
| `subscriptions.open_portal` | Opens the payment provider's page for the card and the invoices. | People, Agents | With “Billing” (`billing.manage`) | In three steps | `POST /api/v1/subscriptions/open_portal` |

### `flags`

Lets a function be on for one organisation, for a share of people or for all.

- Module: `analytics`
- Tables: `analytics.subjects`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `flags.list` | Says which functions are on for the caller, and the numbers of caller and organisation in analytics. | People, Agents | Without a privilege, for what is theirs | Changes nothing | `GET /api/v1/flags` |

### `analytics`

Passes on what the browser reports of errors and use, so that it calls no other site.

- Module: `analytics`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `analytics.forward` | Passes a report of the browser on, without cookies and the visitor's address. | Everybody | Always | Changes nothing | `POST /api/v1/analytics/forward` |

### `app_settings`

Tells everybody how the whole app is set, and the operator's notice.

- Module: `core`
- Tables: `core.app_settings`, `core.announcements`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `app_settings.get` | Shows who can sign up and create an organisation, whether plans are sold, and the notice. | Everybody | Always | Changes nothing | `GET /api/v1/app_settings` |

### `announcements`

Sets and withdraws the notice the operator shows to everybody.

- Module: `core`
- Tables: `core.announcements`

It has no operation: nobody can call it over the API.

### `kept_answers`

Gives a repeated request its first answer, so that nothing is done twice.

- Module: `core`
- Tables: `core.kept_answers`

It has no operation: nobody can call it over the API.

### `limits`

Refuses a caller beyond the limit of a minute, counted for all servers together.

- Module: `core`
- Tables: `core.call_counts`

It has no operation: nobody can call it over the API.

### `health`

Says whether the server runs and reaches its database.

- Module: `core`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `health.live` | Says whether the server runs. | Everybody | Always | Changes nothing | `GET /api/v1/health/live` |
| `health.ready` | Says whether the server reaches its database. | Everybody | Always | Changes nothing | `GET /api/v1/health/ready` |

### `jobs`

Does work after the server has answered, or at a set time.

- Module: `jobs`

It has no operation: nobody can call it over the API.

### `encryption`

Seals values, so that a stolen database or backup does not show them.

- Module: `encryption`
- Tables: `encryption.data_keys`

It has no operation: nobody can call it over the API.

### `accounts`

Calls an outside system with an organisation's account, without ever showing its secret.

- Module: `integrations`
- Tables: `integrations.accounts`

It has no operation: nobody can call it over the API.

### `github`

Reads files of a linked GitHub repository exactly as they were at one commit.

- Module: `integrations`
- Tables: `integrations.github_links`

It has no operation: nobody can call it over the API.

### `sessions`

Starts an agent on a controller's machine, shows how far it has come, and stops it.

- Module: `work/sessions`
- Tables: `work.sessions`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `sessions.list` | Lists the sessions of agents and how far each has come. | People, Agents | With “Read content” (`content.read`) | Changes nothing | `GET /api/v1/sessions` |
| `sessions.start` | Starts an agent with a task on one of the organisation's controllers. | People | With “Change content” (`content.write`) | At once | `POST /api/v1/sessions/start` |
| `sessions.stop` | Stops a session; its key is refused at once, even if the controller cannot be reached. | People, Agents | If they manage the agent, or with “Change content” (`content.write`), also without a recent sign-in | At once | `POST /api/v1/sessions/{id}/stop` |

### `dispatches`

Gives a controller the sessions it is to start or end, and takes its reports.

- Module: `work/sessions`
- Tables: `work.sessions`, `work.controller_contacts`

| Operation | What it does | Who can call it | When they are allowed | How it saves | Address |
| --- | --- | --- | --- | --- | --- |
| `dispatches.list` | Lists the sessions the calling controller is to start or has started, and which it must end. | Controllers | If it concerns the controller itself | Changes nothing | `GET /api/v1/dispatches` |
| `dispatches.claim` | Gives the calling controller a session with a new key; the session's earlier keys stop working. | Controllers | If it concerns the controller itself | In three steps | `POST /api/v1/dispatches/{id}/claim` |
| `dispatches.report` | Records that a session has started or ended on the controller's machine. | Controllers | If it concerns the controller itself | At once | `POST /api/v1/dispatches/{id}/report` |

## Tools

What an agent can call, at `/mcp/o/{id}`, the address of its organisation.

| Tool | What it does | Service | The worst it can do | When the agent is allowed | Must be given to the agent or its role |
| --- | --- | --- | --- | --- | --- |
| `self_read` | Shows the calling agent who it is, what it may do, its tools, its sponsors and the agents below it. | `agents` | Only read | Always | No. It shows an agent only itself. |
| `agents_create` | Creates an agent below the calling one and returns its key, once. | `agents` | Change something in the app | With “Add agents” (`agents.add`) | No. It only carries out the privilege. |

## Events and the live stream

An event is a recorded fact that something changed in an organisation. There is none yet: the table for them comes with the first feature that needs it.

The live stream is something else. It tells an open page that one of these lists changed, and never what is in it.

| List | Who is told |
| --- | --- |
| `audit_entries` | Whoever has “Read content” (`content.read`) |

## Tables

Not listed are those of the sign-in library, which keeps people, organisations, memberships, invitations and subscriptions, and those of the job queue.

| Table | What it keeps | Whose data it holds | Services that use it |
| --- | --- | --- | --- |
| `auth.agents` | Each agent, and the agent that created it. | Nobody's. An agent can be in several organisations; its row goes with the last of them. | `agents`, `oauth_connections` |
| `auth.agent_places` | Each agent's place in an organisation, and the rules for agents it creates there. | An organisation's | `agents`, `oauth_connections` |
| `auth.agent_sponsors` | The people accountable for an agent, and those who were asked but have not accepted. | An organisation's | `users`, `agents`, `oauth_connections` |
| `auth.agent_privileges` | The privileges an agent has beyond its role, each with who gave it. | An organisation's | `agents` |
| `auth.agent_restrictions` | The tools and privileges taken away from an agent, each with who took it. | An organisation's | `agents` |
| `auth.agent_suspensions` | The suspensions of agents; an agent is refused while one stands. | An organisation's | `agents`, `orgs` |
| `auth.agent_connections` | The external agents that people connected, each with its last use and its end. | An organisation's | `users`, `agents`, `oauth_connections`, `orgs` |
| `auth.tool_grants` | The tools given to an agent or a role, each with who gave it. | An organisation's | `roles`, `tool_grants`, `agents` |
| `auth.keys` | Whose each key is, who stands behind it and when it ends, but never the key itself. | An organisation's | `users`, `agents`, `agent_keys`, `runtime_connection_keys`, `orgs` |
| `auth.org_stops` | Each stop of all agents of an organisation: who, why, when, and who lifted it. | An organisation's | `orgs` |
| `auth.org_closings` | The organisations that were closed and wait to be erased, each with the time. | An organisation's | `orgs` |
| `auth.removals` | The people removed from an organisation, so that they are known if they try to come back. | An organisation's | `users` |
| `auth.account_closings` | The accounts that are being erased. | A person's | `users` |
| `auth.exports` | The downloads somebody asked for, each with the sealed key that opens it. | An organisation's, a person's or both | `users`, `orgs`, `exports` |
| `auth.products` | The products, such as Claude Code, whose agents can be connected from outside. | Nobody's. The operator keeps one list, the same for all organisations. | `oauth_connections` |
| `auth.app_roles` | The roles the app brings, where the database can check them. | Nobody's. The roles come with the app and hold in every organisation. | `roles` |
| `auth.sensitive_privileges` | The sensitive privileges, which need a right of their own to be given. | Nobody's. The privileges come with the app and hold in every organisation. | `roles` |
| `auth.app_limits` | The limits of the app, where the database can check them. | Nobody's. The limits come with the app and hold for every organisation. | `users` |
| `audit.entries` | Every change, refusal and sign-in: who, for whom, with which credential, how it ended. | An organisation's, a person's or both | `audit_entries` |
| `billing.plan_limits` | The plans, each with the number of people it allows. | Nobody's. The plans come with the app, for every organisation to choose from. | `subscriptions` |
| `core.kept_answers` | The first answers to the requests of the last day, sealed, for when one is repeated. | An organisation's, a person's or both | `kept_answers` |
| `core.call_counts` | How often each address, credential and agent called in its last minute. | Nobody's. It is numbers of one minute, removed within a day. | `limits` |
| `core.app_settings` | Who can sign up, who can create an organisation, and whether plans are sold. | Nobody's. One row holds for the whole app. | `app_settings` |
| `core.announcements` | The operator's notice, if there is one: a title, a text and perhaps a link. | Nobody's. It is the operator's, and for everybody to read. | `app_settings`, `announcements` |
| `encryption.data_keys` | The keys that seal an organisation's values, themselves sealed with the main key. | An organisation's | `encryption` |
| `integrations.accounts` | An organisation's accounts with outside systems, each with its address and sealed secret. | An organisation's | `accounts` |
| `integrations.github_links` | The GitHub repositories linked to an organisation, each with the branch it reads. | An organisation's | `github` |
| `files.files` | Where each person's picture and each organisation's logo is stored, with its type and size. | An organisation's, a person's or both | `files`, `pictures`, `logos` |
| `analytics.subjects` | The random numbers that stand for an organisation or a person at the analytics service. | An organisation's, a person's or both | `flags` |
| `work.sessions` | The sessions of agents: the sealed task, who started it, how far it came, why it ended. | An organisation's | `sessions`, `dispatches` |
| `work.controller_contacts` | When each controller was last heard from. | An organisation's | `dispatches` |

## Privileges

People and agents have the same ones. Using a sensitive one needs a recent sign-in, as said under the services, but never for stopping something. Only whoever has “Give sensitive privileges to others” (`privileges.grant`) can give it to others.

| Privilege | Name | Sensitive |
| --- | --- | --- |
| Read content | `content.read` | No |
| Change content | `content.write` | No |
| Add agents | `agents.add` | No |
| Manage people and teams | `people.manage` | Yes |
| Manage all agents | `agents.manage` | Yes |
| Make roles | `roles.manage` | Yes |
| Manage controllers | `controllers.manage` | Yes |
| Organisation settings | `orgs.update` | Yes |
| Company sign-in and directory | `company_sign_ins.manage` | Yes |
| Billing | `billing.manage` | Yes |
| Download the organisation's data | `orgs.export` | Yes |
| Delete the organisation and undo that | `orgs.delete` | Yes |
| Stop all agents and lift that | `orgs.stop` | Yes |
| Give sensitive privileges to others | `privileges.grant` | Yes |

## Roles

The app brings these. An organisation can make more of its own.

| Role | Name | Privileges | Agents can have it |
| --- | --- | --- | --- |
| Owner | `owner` | All, those of later features included | No |
| Member | `member` | “Read content” (`content.read`), “Change content” (`content.write`), “Add agents” (`agents.add`) | Yes |
| Collaborator | `collaborator` | “Read content” (`content.read`), “Change content” (`content.write`) | Yes |
| Read only | `read_only` | “Read content” (`content.read`) | Yes |

## Limits

| What | At most |
| --- | --- |
| Members of an organisation, people and agents together | 1000 |
| Roles an organisation makes itself | 20 |
| Teams of an organisation | 100 |
| Levels of agents: an agent, its children, and theirs | 3 |
| Hours for which a sign-in counts as recent | 24 |
| Seconds after which the server gives a request up | 30 |

The key of an agent or a session begins with `cyb_agent_`, that of a controller with `cyb_rt_`.

## Plans

Agents are not counted. Without a plan an organisation has every function, and only the limits above.

| Plan | What it is for | People at most | Days to try it, once | The name of its price at the payment provider |
| --- | --- | --- | --- | --- |
| `test_small` | A small plan for tests, until there are prices. | 5 | 14 | `test_small_monthly` |
| `test_large` | A large plan for tests, until there are prices. | 50 | 14 | `test_large_monthly` |

## Flags

Functions the operator can switch off while the app runs, for everybody or for some.

| Function | While it is off | On while the service for flags does not answer |
| --- | --- | --- |
| `files` | Nobody can upload a picture or logo; existing ones stay and can be removed. | Yes |
| `search` | Nobody can search the organisation, and the console does not offer it. | Yes |

## Jobs

Work the server does after it has answered, or at a set time.

| Job | What it does | When it runs | With whose rights |
| --- | --- | --- | --- |
| `auth.send_mail` | Sends people the mails of the sign-in service, such as an invitation. | After the change that asks for it | The app itself |
| `auth.withdraw_key` | Deletes a withdrawn key, an agent's, a session's or a controller's, from the sign-in service too. | After the change that asks for it | The app itself |
| `auth.build_export` | Builds the sealed download that somebody asked for. | After the change that asks for it | Whoever asked for it, checked again when it runs |
| `auth.erase` | Erases a deleted account, at once, and an organisation 14 days after it was closed. | Every day | The app itself |
| `auth.clean_up` | Removes what withdrawn keys and connections left, old downloads, and what was never finished. | Every day | The app itself |
| `audit.prune` | Deletes entries of the audit log that are older than the operator has set. | Every day | The app itself |
| `core.clean_up` | Deletes counts of past minutes, and day-old first answers unless an effect outside is uncertain. | Every day | The app itself |
| `jobs.clean_up` | Removes jobs that failed on their last attempt, a sealed mail included. | Every day | The app itself |
| `billing.sync_seats` | Tells the payment provider how many people each organisation has, where its number differs. | Every hour | The app itself |
| `files.remove_old` | Removes a picture or logo that was replaced, or whose upload never finished. | A day after the change that asks for it | The app itself |

## Ports

What one module asks of others without knowing them.

| Port | What for | Asked by | Answered by |
| --- | --- | --- | --- |
| `HoldsData` | Hand over, or erase, what is held of an organisation or a person. | `auth` | `core`, `audit`, `encryption`, `integrations`, `files`, `analytics`, `work/sessions` |
| `AgentsStopped` | End the sessions of agents that were stopped. | `auth` | `work/sessions` |
| `BeforeClosing` | Cancel the subscription of an organisation before it closes. | `auth` | `billing` |
| `PrivateFiles` | Store, open and remove a sealed download. | `auth` | `files` |
| `StillAllowed` | Say whether whoever a job runs for may still do it. | `jobs` | `auth` |

## Capabilities and their features

Switched on: `work/sessions`. The others are still to be built.

| Capability | Features |
| --- | --- |
| `org` | `controllers`, `runtimes` |
| `agents` | `registry`, `skills` |
| `workflows` | `processes`, `policies` |
| `evaluations` | `evaluations`, `evaluators`, `scoring` |
| `work` | `projects-and-functions`, `objectives`, `planning`, `sessions`, `waiting-work` |
| `oversight` | `overview`, `boards`, `needs-you`, `proposals-and-decisions` |
| `communication` | `messages`, `channels`, `outside-communication` |
| `learning` | `knowledge` |
| `plugins` | `host` |
| `catalogue` | `browse` |
| `blueprints` | `working-copies`, `import-and-export`, `releases` |

## Environment variables

What a program gets from outside. A secret is never printed, logged or committed. A variable that only names the file of a key is no secret itself; the file is.

| Variable | What for | Read by | Secret | Without it |
| --- | --- | --- | --- | --- |
| `DATABASE_URL` | The database, as the owner of its tables, who sees every organisation. | Only the server's commands | Yes | Whatever reads it does not start. |
| `APP_DATABASE_URL` | The database, as a role that owns no table and sees one organisation at a time. | Server and its commands | Yes | Whatever reads it does not start. |
| `DATABASE_MAX_CONNECTIONS` | The most connections the server keeps open to the database. | Server and its commands | No | It is `10`. It can be a whole number from 1 to 4294967295. |
| `SERVER_ADDR` | Where the server listens. | Server and its commands | No | It is `127.0.0.1:3000`. |
| `SHUTDOWN_SECONDS` | How many seconds running requests get to finish when the server stops. | Server and its commands | No | It is `25`. It can be a whole number from 1 to 4294967295. |
| `MCP_ALLOWED_HOSTS` | The host names the MCP server answers to, separated by commas. | Server and its commands | No | Whatever reads it does not start. |
| `READS_PER_MINUTE` | The most reads from one address. | Server and its commands | No | It is `600`. It can be a whole number from 1 to 4294967295. |
| `WRITES_PER_MINUTE` | The most other requests from one address. On the MCP server only refused credentials count. | Server and its commands | No | It is `120`. It can be a whole number from 1 to 4294967295. |
| `CALLER_REQUESTS_PER_MINUTE` | The most requests with one credential. An agent and all below it count as one. | Server and its commands | No | It is `300`. It can be a whole number from 1 to 4294967295. |
| `RISKY_CALLS_PER_MINUTE` | The most destructive and external calls by an agent and all below it. | Server and its commands | No | It is `20`. It can be a whole number from 1 to 4294967295. |
| `FIELD_KEK_FILE` | The file with the main encryption key: 32 random bytes only its owner can read. | Server and its commands | No | Whatever reads it does not start. |
| `FIELD_KEK_PREVIOUS_FILE` | The file with the main key before, while it is being replaced. | Server and its commands | No | Only what the present main key sealed can be opened. |
| `AUDIT_RETENTION_DAYS` | How many days the audit log keeps an entry. | Server and its commands | No | It is `365`. It can be a whole number from 1 to 4294967295. |
| `ERASURES_FILE` | The list of what was erased, by which it is erased again after a restore. | Server and its commands | No | Whatever reads it does not start. |
| `FILES_URL` | Where uploaded files are kept: a folder as `file:///…`, or a bucket as `s3://…`. | Server and its commands | No | Whatever reads it does not start. |
| `GITHUB_APP_ID` | The number of our app at GitHub. | Server and its commands | No | No organisation can connect GitHub. |
| `GITHUB_APP_KEY_FILE` | The file with the private key of our app at GitHub. | Server and its commands | No | No organisation can connect GitHub. |
| `POSTHOG_FLAGS_KEY` | Reads the flags at PostHog. | Server and its commands | Yes | Every flag has its default. |
| `POSTHOG_ERASE_KEY` | Deletes at PostHog what is held of somebody. | Server and its commands | Yes | Nothing is sent to PostHog. |
| `AUTH_BRIDGE_URL` | Where the server asks the sign-in service to make and withdraw keys. | Server and its commands | No | Whatever reads it does not start. |
| `AUTH_BRIDGE_SECRET` | Proves to the sign-in service that the server is asking. | Server and its commands, Sign-in service | Yes | It does not start without at least 32 characters. |
| `BETTER_AUTH_URL` | The address people open. Links in mails begin with it. | Server and its commands, Sign-in service, Server of the pages | No | Whatever reads it does not start. |
| `CLIENT_IP_HEADER` | The header in which our own proxy names the address of a caller. | Server and its commands, Sign-in service | No | The address of a caller is unknown, and no limit counts by it. |
| `POSTHOG_PROJECT_TOKEN` | Names our project at PostHog when something is sent there. It is public. | Server and its commands, Sign-in service, Build | No | Nothing is sent to PostHog. |
| `POSTHOG_HOST` | The address of PostHog. | Server and its commands, Sign-in service, Build | No | Nothing is sent to PostHog. |
| `BETTER_AUTH_SECRETS` | Sign sessions and seal values: `2:<newest>,1:<older>`. An older one only opens. | Sign-in service | Yes | It does not start without versioned secrets, each with at least 32 characters. |
| `REMOVAL_HASH_KEY` | Makes the fingerprints that recognise a removed person. It is never replaced. | Sign-in service | Yes | It does not start without at least 32 characters. |
| `AUTH_DATABASE_URL` | The database, as the role of the sign-in service. | Sign-in service | Yes | Whatever reads it does not start. |
| `AUTH_HOST` | Where the sign-in service listens. | Sign-in service | No | It is `127.0.0.1`. |
| `AUTH_PORT` | The port of the sign-in service. | Sign-in service | No | It is `3100`. It can be a whole number from 1 to 4294967295. |
| `AUTH_TRUSTED_ORIGINS` | The sites whose pages can call the sign-in service, separated by commas. | Sign-in service | No | Whatever reads it does not start. |
| `AUTH_REQUEST_LIMIT` | The most requests from one address to one path without ten seconds of pause. | Sign-in service | No | It is `100`. It can be a whole number from 1 to 4294967295. |
| `AUTH_BRIDGE_HOST` | Where the sign-in service listens for the server. | Sign-in service | No | It is `127.0.0.1`. |
| `AUTH_BRIDGE_PORT` | The port on which it listens for the server. | Sign-in service | No | It is `3101`. It can be a whole number from 1 to 4294967295. |
| `SMTP_URL` | The mail server, with the name and the password for it. | Sign-in service | Yes | Whatever reads it does not start. |
| `MAIL_FROM` | The sender of every mail. | Sign-in service | No | Whatever reads it does not start. |
| `BREACHED_PASSWORD_CHECK` | Whether a new password is looked up among leaked ones. | Sign-in service | No | It is `true`. |
| `GOOGLE_CLIENT_ID` | Names the app to Google when somebody signs in with it. | Sign-in service | No | Nobody can sign in with Google. |
| `GOOGLE_CLIENT_SECRET` | Proves to Google that the app is asking. | Sign-in service | Yes | Nobody can sign in with Google. |
| `GITHUB_CLIENT_ID` | Names the app to GitHub when somebody signs in with it. | Sign-in service | No | Nobody can sign in with GitHub. |
| `GITHUB_CLIENT_SECRET` | Proves to GitHub that the app is asking. | Sign-in service | Yes | Nobody can sign in with GitHub. |
| `MICROSOFT_CLIENT_ID` | Names the app to Microsoft when somebody signs in with it. | Sign-in service | No | Nobody can sign in with Microsoft. |
| `MICROSOFT_CLIENT_SECRET` | Proves to Microsoft that the app is asking. | Sign-in service | Yes | Nobody can sign in with Microsoft. |
| `TURNSTILE_SECRET_KEY` | Asks the robot check whether a person signs up. | Sign-in service | Yes | Whatever reads it does not start. |
| `STRIPE_SECRET_KEY` | Our account at Stripe. | Sign-in service | Yes | Nobody can buy a plan. |
| `STRIPE_WEBHOOK_SECRET` | Proves that a message comes from Stripe. | Sign-in service | Yes | Nobody can buy a plan. |
| `CONSOLE_HOST` | Where the server of the pages listens. | Server of the pages | No | It is `127.0.0.1`. |
| `CONSOLE_PORT` | The port of the server of the pages. | Server of the pages | No | It is `8080`. It can be a whole number from 1 to 4294967295. |
| `ENGINE_URL` | The address of the server. | Server of the pages, Controller | No | Whatever reads it does not start. |
| `CYBORG_DESKTOP_DEV` | `1` lets the desktop app open an address on this machine. | Desktop app | No | It opens only the address it was built with. |
| `ENGINE_ORG` | The organisation the controller works for. | Controller | No | Whatever reads it does not start. |
| `CONNECTION_KEY_FILE` | The file with the controller's key. Only its owner can read it. | Controller | No | Whatever reads it does not start. |
| `OMNIGENT_URL` | The address of Omnigent, which runs the sessions. | Controller | No | Whatever reads it does not start. |
| `OMNIGENT_TOKENS_FILE` | The file in which Omnigent's own sign-in keeps its token fresh. | Controller | No | Whatever reads it does not start. |
| `OMNIGENT_HOST_ID` | The machine in Omnigent on which agents run. | Controller | No | Whatever reads it does not start. |
| `OMNIGENT_WORKSPACE` | The folder on that machine in which agents start. | Controller | No | Whatever reads it does not start. |
| `REVISION` | The commit the program was built from. | Server and its commands, Sign-in service, Server of the pages, Controller | No | It is `dev`. |
| `RUST_LOG` | How much is logged. | Server and its commands, Controller | No | It is `info`. |
| `OTEL_EXPORTER_OTLP_ENDPOINT` | Where traces are sent. | Server and its commands, Sign-in service, Server of the pages, Controller | No | No trace is sent. |
| `OTEL_RESOURCE_ATTRIBUTES` | Names the environment in every trace. | Server and its commands, Sign-in service, Server of the pages, Controller | No | A trace names no environment. |
| `PUBLIC_ADDRESS` | The address written into the pages of the public site. | Build | No | Whatever reads it does not start. |
| `TURNSTILE_SITE_KEY` | Shows the robot check on the sign-up screen. It is public. | Build | No | Whatever reads it does not start. |
| `POSTHOG_API_KEY` | Hands PostHog the maps that make an error readable. | Build | Yes | Errors name places in the built code. |
| `POSTHOG_PROJECT_ID` | The project at PostHog that gets those maps. | Build | No | Errors name places in the built code. |
| `ALERT_EMAIL` | Who gets the alerts. | Scripts that deploy and watch | No | Whatever reads it does not start. |
| `GRAFANA_ADMIN_PASSWORD` | Opens the pages with logs and traces. | Scripts that deploy and watch | Yes | Whatever reads it does not start. |
| `DEPLOY_GITHUB_TOKEN_FILE` | The file with the token that fetches our images. | Scripts that deploy and watch | No | Whatever reads it does not start. |
| `MAILPIT_URL` | The mailbox in which tests read the mails that were sent. | Tests | No | It is `http://127.0.0.1:8025`. |
| `PGHOST` | Where tests find a database: a host, or the folder with its socket. | Tests | No | It is `localhost`. |
| `SMOKE_URL` | The running app the smoke test visits. | Tests | No | The browser tests start the app themselves. |
| `NODE_ENV` | `production`, `development` or `test`. Libraries for Node.js read it. | Sign-in service, Server of the pages, Tests | No | Whatever reads it does not start. |

### In a hosted app

Hosted is every server, sign-in service and page server whose `BETTER_AUTH_URL` names anything but the machine itself, staging included, and every packaged desktop app. There, a program that reads one of these does not start unless this holds.

| Variable | What must hold |
| --- | --- |
| `CLIENT_IP_HEADER` | Is set |
| `BREACHED_PASSWORD_CHECK` | Is `true` |
| `CYBORG_DESKTOP_DEV` | Is not set |
| `NODE_ENV` | Is `production` |
| `TURNSTILE_SECRET_KEY` | Is set, and not to `1x0000000000000000000000000000000AA` |

### Set together

Or not at all: a program that finds only some of those it reads does not start.

- `POSTHOG_PROJECT_TOKEN`, `POSTHOG_HOST`, `POSTHOG_ERASE_KEY`
- `STRIPE_SECRET_KEY`, `STRIPE_WEBHOOK_SECRET`
