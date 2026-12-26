//! Tools, audit log, live stream, search, files, billing and the other shared modules.

use super::{ANYONE, Address, May, Operation, PEOPLE, PEOPLE_AND_AGENTS, Writes};

pub(super) const OPERATIONS: &[Operation] = &[
    // The address is fixed by the standard with which a program finds out where to sign in.
    Operation {
        name: "mcp_addresses.describe",
        does: "Names the sign-in service to a program that asks at an organisation's MCP address.",
        address: Address::Get("/.well-known/oauth-protected-resource/mcp/o/{id}"),
        callers: ANYONE,
        may: May::Public,
        writes: Writes::Nothing,
    },
    Operation {
        name: "audit_entries.list",
        does: "Lists what people, agents, controllers, the operator and the app did in the \
               organisation.",
        address: Address::Get("/api/v1/audit_entries"),
        callers: PEOPLE_AND_AGENTS,
        may: May::Privilege("content.read"),
        writes: Writes::Nothing,
    },
    Operation {
        name: "audit_entries.list_own",
        does: "Lists the caller's sign-ins, failed ones too, and the changes to their account.",
        address: Address::Get("/api/v1/audit_entries/own"),
        callers: PEOPLE,
        may: May::Own,
        writes: Writes::Nothing,
    },
    Operation {
        name: "events.stream",
        does: "Says as it happens which lists of the organisation changed, but not what is in \
               them.",
        address: Address::Get("/api/v1/events/stream"),
        callers: PEOPLE_AND_AGENTS,
        may: May::Privilege("content.read"),
        writes: Writes::Nothing,
    },
    // Reads only, but the words searched for are private and so not part of the address.
    Operation {
        name: "search.query",
        does: "Finds up to ten people, ten agents and ten log entries by the beginnings of words.",
        address: Address::Post("/api/v1/search/query"),
        callers: PEOPLE_AND_AGENTS,
        may: May::Privilege("content.read"),
        writes: Writes::Nothing,
    },
    // The pictures of the caller's organisation count as the caller's.
    Operation {
        name: "files.get",
        does: "Delivers one picture; one the caller may not see counts as not found.",
        address: Address::Get("/api/v1/files/{id}"),
        callers: PEOPLE_AND_AGENTS,
        may: May::Own,
        writes: Writes::Nothing,
    },
    Operation {
        name: "pictures.set",
        does: "Sets the caller's picture, without hidden data such as where it was taken.",
        address: Address::Post("/api/v1/pictures/set"),
        callers: PEOPLE,
        may: May::Own,
        writes: Writes::InThreeSteps,
    },
    Operation {
        name: "pictures.remove",
        does: "Removes the caller's picture.",
        address: Address::Post("/api/v1/pictures/remove"),
        callers: PEOPLE,
        may: May::Own,
        writes: Writes::InThreeSteps,
    },
    Operation {
        name: "logos.set",
        does: "Sets the organisation's logo, which its members see.",
        address: Address::Post("/api/v1/logos/set"),
        callers: PEOPLE_AND_AGENTS,
        may: May::Privilege("orgs.update"),
        writes: Writes::InThreeSteps,
    },
    Operation {
        name: "logos.remove",
        does: "Removes the organisation's logo.",
        address: Address::Post("/api/v1/logos/remove"),
        callers: PEOPLE_AND_AGENTS,
        may: May::Privilege("orgs.update"),
        writes: Writes::InThreeSteps,
    },
    Operation {
        name: "subscriptions.get",
        does: "Shows the organisation's plan, its trial and how many people it is paid for.",
        address: Address::Get("/api/v1/subscriptions"),
        callers: PEOPLE_AND_AGENTS,
        may: May::Privilege("billing.manage"),
        writes: Writes::Nothing,
    },
    Operation {
        name: "subscriptions.start",
        does: "Opens the payment page for a plan, which counts once the payment provider confirms \
               it.",
        address: Address::Post("/api/v1/subscriptions/start"),
        callers: PEOPLE_AND_AGENTS,
        may: May::Privilege("billing.manage"),
        writes: Writes::InThreeSteps,
    },
    Operation {
        name: "subscriptions.cancel",
        does: "Cancels the plan, which runs until the paid time is over.",
        address: Address::Post("/api/v1/subscriptions/cancel"),
        callers: PEOPLE_AND_AGENTS,
        may: May::Privilege("billing.manage"),
        writes: Writes::InThreeSteps,
    },
    Operation {
        name: "subscriptions.restore",
        does: "Takes a cancellation back while the paid time still runs.",
        address: Address::Post("/api/v1/subscriptions/restore"),
        callers: PEOPLE_AND_AGENTS,
        may: May::Privilege("billing.manage"),
        writes: Writes::InThreeSteps,
    },
    Operation {
        name: "subscriptions.open_portal",
        does: "Opens the payment provider's page for the card and the invoices.",
        address: Address::Post("/api/v1/subscriptions/open_portal"),
        callers: PEOPLE_AND_AGENTS,
        may: May::Privilege("billing.manage"),
        writes: Writes::InThreeSteps,
    },
    Operation {
        name: "flags.list",
        does: "Says which functions are on for the caller, and the numbers of caller and \
               organisation in analytics.",
        address: Address::Get("/api/v1/flags"),
        callers: PEOPLE_AND_AGENTS,
        may: May::Own,
        writes: Writes::Nothing,
    },
    // Passes on what the browser sends to the analytics service.
    Operation {
        name: "analytics.forward",
        does: "Passes a report of the browser on, without cookies and the visitor's address.",
        address: Address::Post("/api/v1/analytics/forward"),
        callers: ANYONE,
        may: May::Public,
        writes: Writes::Nothing,
    },
    Operation {
        name: "app_settings.get",
        does: "Shows who can sign up and create an organisation, whether plans are sold, and the \
               notice.",
        address: Address::Get("/api/v1/app_settings"),
        callers: ANYONE,
        may: May::Public,
        writes: Writes::Nothing,
    },
    Operation {
        name: "health.live",
        does: "Says whether the server runs.",
        address: Address::Get("/api/v1/health/live"),
        callers: ANYONE,
        may: May::Public,
        writes: Writes::Nothing,
    },
    Operation {
        name: "health.ready",
        does: "Says whether the server reaches its database.",
        address: Address::Get("/api/v1/health/ready"),
        callers: ANYONE,
        may: May::Public,
        writes: Writes::Nothing,
    },
];
