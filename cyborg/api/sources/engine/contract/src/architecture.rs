//! The architecture of the whole app: its features, its services with their tables, the ports
//! between them, its jobs, and the rules that hold everywhere.

/// A part of the product.
pub struct Capability {
    /// The name of its folder.
    pub name: &'static str,
    /// Its features, each by the name of its folder.
    pub features: &'static [&'static str],
}

/// Every capability, those still to be built included.
pub const CAPABILITIES: &[Capability] = &[
    Capability { name: "org", features: &["controllers", "runtimes"] },
    Capability { name: "agents", features: &["registry", "skills"] },
    Capability { name: "workflows", features: &["processes", "policies"] },
    Capability { name: "evaluations", features: &["evaluations", "evaluators", "scoring"] },
    Capability {
        name: "work",
        features: &[
            "projects-and-functions",
            "objectives",
            "planning",
            "sessions",
            "waiting-work",
        ],
    },
    Capability {
        name: "oversight",
        features: &["overview", "boards", "needs-you", "proposals-and-decisions"],
    },
    Capability {
        name: "communication",
        features: &["messages", "channels", "outside-communication"],
    },
    Capability { name: "learning", features: &["knowledge"] },
    Capability { name: "plugins", features: &["host"] },
    Capability { name: "catalogue", features: &["browse"] },
    Capability {
        name: "blueprints",
        features: &["working-copies", "import-and-export", "releases"],
    },
];

/// The features the app runs, as `<capability>/<feature>`.
pub const ENABLED_FEATURES: &[&str] = &["work/sessions"];

/// What the app can do, whichever surface asks.
pub struct Service {
    /// The resource it serves. The names of its operations begin with it.
    pub name: &'static str,
    /// What it does for whom, in one sentence.
    pub does: &'static str,
    /// The shared module or the feature that holds its code.
    pub module: &'static str,
    /// The tables of its own module that it reads or writes, also through a function or a guard of
    /// the database. What it reaches through another module stands with that module. Not named are
    /// those behind every call: the check of the caller, the audit entry and the kept answer.
    pub tables: &'static [&'static str],
}

/// Every service.
pub const SERVICES: &[Service] = &[
    Service {
        name: "users",
        does: "Invites people, gives them roles, removes them, and hands over or erases a \
               person's own data.",
        module: "auth",
        tables: &[
            "auth.removals",
            "auth.keys",
            "auth.agent_connections",
            "auth.agent_sponsors",
            "auth.account_closings",
            "auth.exports",
            "auth.app_limits",
        ],
    },
    Service {
        name: "roles",
        does: "Makes the roles an organisation adds to the app's own, and gives tools to a role.",
        module: "auth",
        tables: &[
            "auth.app_roles",
            "auth.sensitive_privileges",
            "auth.tool_grants",
        ],
    },
    Service {
        name: "tool_grants",
        does: "Says which agent or role has which tool, and gives or takes one agent's tools.",
        module: "auth",
        tables: &["auth.tool_grants"],
    },
    Service {
        name: "agents",
        does: "Adds agents, sets what each may do and who sponsors it, suspends and removes them.",
        module: "auth",
        tables: &[
            "auth.agents",
            "auth.agent_places",
            "auth.agent_sponsors",
            "auth.agent_privileges",
            "auth.agent_restrictions",
            "auth.agent_suspensions",
            "auth.agent_connections",
            "auth.keys",
            "auth.tool_grants",
        ],
    },
    Service {
        name: "agent_keys",
        does: "Makes and ends the keys with which agents call the app.",
        module: "auth",
        tables: &["auth.keys"],
    },
    Service {
        name: "runtime_connection_keys",
        does: "Makes and ends the keys of controllers, the programs that run agents on a machine.",
        module: "auth",
        tables: &["auth.keys"],
    },
    Service {
        name: "oauth_connections",
        does: "Lets a person connect an external agent, such as their own Claude Code, and \
               withdraw it.",
        module: "auth",
        tables: &[
            "auth.agent_connections",
            "auth.products",
            "auth.agents",
            "auth.agent_places",
            "auth.agent_sponsors",
        ],
    },
    Service {
        name: "company_sign_ins",
        does: "Connects the sign-in a company runs for its own people to its organisation.",
        module: "auth",
        tables: &[],
    },
    Service {
        name: "directories",
        does: "Connects a company's staff directory, which adds people to its organisation and \
               removes them.",
        module: "auth",
        tables: &[],
    },
    Service {
        name: "orgs",
        does: "Shows and changes an organisation, stops all its agents, hands over its data and \
               deletes it.",
        module: "auth",
        tables: &[
            "auth.org_stops",
            "auth.org_closings",
            "auth.agent_suspensions",
            "auth.agent_connections",
            "auth.keys",
            "auth.exports",
        ],
    },
    Service {
        name: "exports",
        does: "Hands a finished download to whoever asked for it.",
        module: "auth",
        tables: &["auth.exports"],
    },
    Service {
        name: "mcp_addresses",
        does: "Tells a program where to sign in before it uses an organisation's tools.",
        module: "mcp",
        tables: &[],
    },
    Service {
        name: "audit_entries",
        does: "Shows who did what, for whom and with which credential.",
        module: "audit",
        tables: &["audit.entries"],
    },
    Service {
        name: "events",
        does: "Tells an open page at once that a list changed, so that it loads the list again.",
        module: "realtime",
        tables: &[],
    },
    Service {
        name: "search",
        does: "Finds people, agents and entries of the audit log by the words somebody types.",
        module: "search",
        tables: &[],
    },
    Service {
        name: "files",
        does: "Shows a stored picture to those who may see it.",
        module: "files",
        tables: &["files.files"],
    },
    Service {
        name: "pictures",
        does: "Stores and removes a person's own picture.",
        module: "files",
        tables: &["files.files"],
    },
    Service {
        name: "logos",
        does: "Stores and removes the logo of an organisation.",
        module: "files",
        tables: &["files.files"],
    },
    Service {
        name: "subscriptions",
        does: "Lets an organisation choose a plan, try it, pay for it and cancel it.",
        module: "billing",
        tables: &["billing.plan_limits"],
    },
    Service {
        name: "flags",
        does: "Lets a function be on for one organisation, for a share of people or for all.",
        module: "analytics",
        tables: &["analytics.subjects"],
    },
    Service {
        name: "analytics",
        does: "Passes on what the browser reports of errors and use, so that it calls no other \
               site.",
        module: "analytics",
        tables: &[],
    },
    Service {
        name: "app_settings",
        does: "Tells everybody how the whole app is set, and the operator's notice.",
        module: "core",
        tables: &["core.app_settings", "core.announcements"],
    },
    Service {
        name: "announcements",
        does: "Sets and withdraws the notice the operator shows to everybody.",
        module: "core",
        tables: &["core.announcements"],
    },
    Service {
        name: "kept_answers",
        does: "Gives a repeated request its first answer, so that nothing is done twice.",
        module: "core",
        tables: &["core.kept_answers"],
    },
    Service {
        name: "limits",
        does: "Refuses a caller beyond the limit of a minute, counted for all servers together.",
        module: "core",
        tables: &["core.call_counts"],
    },
    Service {
        name: "health",
        does: "Says whether the server runs and reaches its database.",
        module: "core",
        tables: &[],
    },
    Service {
        name: "jobs",
        does: "Does work after the server has answered, or at a set time.",
        module: "jobs",
        tables: &[],
    },
    Service {
        name: "encryption",
        does: "Seals values, so that a stolen database or backup does not show them.",
        module: "encryption",
        tables: &["encryption.data_keys"],
    },
    Service {
        name: "accounts",
        does: "Calls an outside system with an organisation's account, without ever showing its \
               secret.",
        module: "integrations",
        tables: &["integrations.accounts"],
    },
    Service {
        name: "github",
        does: "Reads files of a linked GitHub repository exactly as they were at one commit.",
        module: "integrations",
        tables: &["integrations.github_links"],
    },
    Service {
        name: "sessions",
        does: "Starts an agent on a controller's machine, shows how far it has come, and stops it.",
        module: "work/sessions",
        tables: &["work.sessions"],
    },
    Service {
        name: "dispatches",
        does: "Gives a controller the sessions it is to start or end, and takes its reports.",
        module: "work/sessions",
        tables: &["work.sessions", "work.controller_contacts"],
    },
];

/// A table of ours. Those of the sign-in library and of the job queue are not entered here.
pub struct Table {
    /// `<schema>.<table>`.
    pub name: &'static str,
    /// What is in it, in one sentence.
    pub keeps: &'static str,
    /// Whose data it holds, and so who can download it and with whom it is erased.
    pub holds: DataOf,
}

/// The owner of the rows of a table.
pub enum DataOf {
    /// An organisation's, named in the column `org_id`.
    Org,
    /// A person's own, named in the column `person_id`.
    Person,
    /// Some rows name an organisation, some a person, some both. A row goes with whichever is
    /// erased first.
    OrgOrPerson,
    /// Nobody's, for the reason given.
    Nobody(&'static str),
}

/// Every table of ours.
pub const TABLES: &[Table] = &[
    Table {
        name: "auth.agents",
        keeps: "Each agent, and the agent that created it.",
        holds: DataOf::Nobody(
            "An agent can be in several organisations; its row goes with the last of them.",
        ),
    },
    Table {
        name: "auth.agent_places",
        keeps: "Each agent's place in an organisation, and the rules for agents it creates there.",
        holds: DataOf::Org,
    },
    Table {
        name: "auth.agent_sponsors",
        keeps: "The people accountable for an agent, and those who were asked but have not \
                accepted.",
        holds: DataOf::Org,
    },
    Table {
        name: "auth.agent_privileges",
        keeps: "The privileges an agent has beyond its role, each with who gave it.",
        holds: DataOf::Org,
    },
    Table {
        name: "auth.agent_restrictions",
        keeps: "The tools and privileges taken away from an agent, each with who took it.",
        holds: DataOf::Org,
    },
    Table {
        name: "auth.agent_suspensions",
        keeps: "The suspensions of agents; an agent is refused while one stands.",
        holds: DataOf::Org,
    },
    Table {
        name: "auth.agent_connections",
        keeps: "The external agents that people connected, each with its last use and its end.",
        holds: DataOf::Org,
    },
    Table {
        name: "auth.tool_grants",
        keeps: "The tools given to an agent or a role, each with who gave it.",
        holds: DataOf::Org,
    },
    Table {
        name: "auth.keys",
        keeps: "Whose each key is, who stands behind it and when it ends, but never the key \
                itself.",
        holds: DataOf::Org,
    },
    Table {
        name: "auth.org_stops",
        keeps: "Each stop of all agents of an organisation: who, why, when, and who lifted it.",
        holds: DataOf::Org,
    },
    Table {
        name: "auth.org_closings",
        keeps: "The organisations that were closed and wait to be erased, each with the time.",
        holds: DataOf::Org,
    },
    Table {
        name: "auth.removals",
        keeps: "The people removed from an organisation, so that they are known if they try to \
                come back.",
        holds: DataOf::Org,
    },
    Table {
        name: "auth.account_closings",
        keeps: "The accounts that are being erased.",
        holds: DataOf::Person,
    },
    Table {
        name: "auth.exports",
        keeps: "The downloads somebody asked for, each with the sealed key that opens it.",
        holds: DataOf::OrgOrPerson,
    },
    Table {
        name: "auth.products",
        keeps: "The products, such as Claude Code, whose agents can be connected from outside.",
        holds: DataOf::Nobody("The operator keeps one list, the same for all organisations."),
    },
    Table {
        name: "auth.app_roles",
        keeps: "The roles the app brings, where the database can check them.",
        holds: DataOf::Nobody("The roles come with the app and hold in every organisation."),
    },
    Table {
        name: "auth.sensitive_privileges",
        keeps: "The sensitive privileges, which need a right of their own to be given.",
        holds: DataOf::Nobody("The privileges come with the app and hold in every organisation."),
    },
    Table {
        name: "auth.app_limits",
        keeps: "The limits of the app, where the database can check them.",
        holds: DataOf::Nobody("The limits come with the app and hold for every organisation."),
    },
    Table {
        name: "audit.entries",
        keeps: "Every change, refusal and sign-in: who, for whom, with which credential, how it \
                ended.",
        holds: DataOf::OrgOrPerson,
    },
    Table {
        name: "billing.plan_limits",
        keeps: "The plans, each with the number of people it allows.",
        holds: DataOf::Nobody(
            "The plans come with the app, for every organisation to choose from.",
        ),
    },
    Table {
        name: "core.kept_answers",
        keeps: "The first answers to the requests of the last day, sealed, for when one is \
                repeated.",
        holds: DataOf::OrgOrPerson,
    },
    Table {
        name: "core.call_counts",
        keeps: "How often each address, credential and agent called in its last minute.",
        holds: DataOf::Nobody("It is numbers of one minute, removed within a day."),
    },
    Table {
        name: "core.app_settings",
        keeps: "Who can sign up, who can create an organisation, and whether plans are sold.",
        holds: DataOf::Nobody("One row holds for the whole app."),
    },
    Table {
        name: "core.announcements",
        keeps: "The operator's notice, if there is one: a title, a text and perhaps a link.",
        holds: DataOf::Nobody("It is the operator's, and for everybody to read."),
    },
    Table {
        name: "encryption.data_keys",
        keeps: "The keys that seal an organisation's values, themselves sealed with the main key.",
        holds: DataOf::Org,
    },
    Table {
        name: "integrations.accounts",
        keeps: "An organisation's accounts with outside systems, each with its address and sealed \
                secret.",
        holds: DataOf::Org,
    },
    Table {
        name: "integrations.github_links",
        keeps: "The GitHub repositories linked to an organisation, each with the branch it reads.",
        holds: DataOf::Org,
    },
    Table {
        name: "files.files",
        keeps: "Where each person's picture and each organisation's logo is stored, with its type \
                and size.",
        holds: DataOf::OrgOrPerson,
    },
    Table {
        name: "analytics.subjects",
        keeps: "The random numbers that stand for an organisation or a person at the analytics \
                service.",
        holds: DataOf::OrgOrPerson,
    },
    Table {
        name: "work.sessions",
        keeps: "The sessions of agents: the sealed task, who started it, how far it came, why it \
                ended.",
        holds: DataOf::Org,
    },
    Table {
        name: "work.controller_contacts",
        keeps: "When each controller was last heard from.",
        holds: DataOf::Org,
    },
];

/// A question or a request from one module to another it does not know. The server connects them.
pub struct Port {
    /// The name of its trait in the kernel.
    pub name: &'static str,
    /// What a module that fills it does.
    pub purpose: &'static str,
    /// The module that asks.
    pub asked_by: &'static str,
    /// The modules that answer.
    pub filled_by: &'static [&'static str],
}

/// Every port.
pub const PORTS: &[Port] = &[
    Port {
        name: "HoldsData",
        purpose: "Hand over, or erase, what is held of an organisation or a person.",
        asked_by: "auth",
        filled_by: &[
            "core",
            "audit",
            "encryption",
            "integrations",
            "files",
            "analytics",
            "work/sessions",
        ],
    },
    Port {
        name: "AgentsStopped",
        purpose: "End the sessions of agents that were stopped.",
        asked_by: "auth",
        filled_by: &["work/sessions"],
    },
    Port {
        name: "BeforeClosing",
        purpose: "Cancel the subscription of an organisation before it closes.",
        asked_by: "auth",
        filled_by: &["billing"],
    },
    Port {
        name: "PrivateFiles",
        purpose: "Store, open and remove a sealed download.",
        asked_by: "auth",
        filled_by: &["files"],
    },
    Port {
        name: "StillAllowed",
        purpose: "Say whether whoever a job runs for may still do it.",
        asked_by: "jobs",
        filled_by: &["auth"],
    },
];

/// Work the server does after it has answered, or at a set time.
pub struct Job {
    /// `<module>.<act>`.
    pub name: &'static str,
    /// What it does for whom, in one sentence.
    pub does: &'static str,
    /// On whose rights it depends.
    pub runs_for: RunsFor,
    /// When it runs.
    pub when: When,
}

/// Whom a job runs for.
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum RunsFor {
    /// The app itself. It depends on nobody's rights.
    System,
    /// Whoever asked for it. Their rights are checked again when it runs.
    Caller,
}

/// The time of a job.
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum When {
    /// As soon as the change that added it is saved.
    AfterChange,
    /// A day after that change.
    OneDayAfterChange,
    /// Every hour.
    Hourly,
    /// Every day.
    Daily,
}

/// Every job.
pub const JOBS: &[Job] = &[
    Job {
        name: "auth.send_mail",
        does: "Sends people the mails of the sign-in service, such as an invitation.",
        runs_for: RunsFor::System,
        when: When::AfterChange,
    },
    // It serves every kind of key, and runs even if whoever asked for the key has lost every right.
    Job {
        name: "auth.withdraw_key",
        does: "Deletes a withdrawn key, an agent's, a session's or a controller's, from the \
               sign-in service too.",
        runs_for: RunsFor::System,
        when: When::AfterChange,
    },
    Job {
        name: "auth.build_export",
        does: "Builds the sealed download that somebody asked for.",
        runs_for: RunsFor::Caller,
        when: When::AfterChange,
    },
    // Closing one's own account also adds it at once.
    Job {
        name: "auth.erase",
        does: "Erases a deleted account, at once, and an organisation 14 days after it was closed.",
        runs_for: RunsFor::System,
        when: When::Daily,
    },
    Job {
        name: "auth.clean_up",
        does: "Removes what withdrawn keys and connections left, old downloads, and what was never \
               finished.",
        runs_for: RunsFor::System,
        when: When::Daily,
    },
    Job {
        name: "audit.prune",
        does: "Deletes entries of the audit log that are older than the operator has set.",
        runs_for: RunsFor::System,
        when: When::Daily,
    },
    Job {
        name: "core.clean_up",
        does: "Deletes counts of past minutes, and day-old first answers unless an \
               effect outside is uncertain.",
        runs_for: RunsFor::System,
        when: When::Daily,
    },
    Job {
        name: "jobs.clean_up",
        does: "Removes jobs that failed on their last attempt, a sealed mail included.",
        runs_for: RunsFor::System,
        when: When::Daily,
    },
    Job {
        name: "billing.sync_seats",
        does: "Tells the payment provider how many people each organisation has, where its number \
               differs.",
        runs_for: RunsFor::System,
        when: When::Hourly,
    },
    Job {
        name: "files.remove_old",
        does: "Removes a picture or logo that was replaced, or whose upload never finished.",
        runs_for: RunsFor::System,
        when: When::OneDayAfterChange,
    },
];

/// A list whose changes the live stream announces. It announces that the list changed, never what
/// is in it.
pub struct Topic {
    /// The service whose list it is.
    pub name: &'static str,
    /// The privilege a caller needs to be told.
    pub privilege: &'static str,
}

/// Every topic of the live stream.
pub const TOPICS: &[Topic] = &[Topic { name: "audit_entries", privilege: "content.read" }];

/// One thing somebody may do. People and agents have the same privileges.
pub struct Privilege {
    /// `<what>.<verb>`.
    pub name: &'static str,
    /// What the console calls it.
    pub label: &'static str,
    /// Using it needs a recent sign-in, and giving it to somebody needs `privileges.grant`.
    pub is_sensitive: bool,
}

/// Every privilege.
pub const PRIVILEGES: &[Privilege] = &[
    Privilege { name: "content.read", label: "Read content", is_sensitive: false },
    Privilege { name: "content.write", label: "Change content", is_sensitive: false },
    Privilege { name: "agents.add", label: "Add agents", is_sensitive: false },
    Privilege { name: "people.manage", label: "Manage people and teams", is_sensitive: true },
    Privilege { name: "agents.manage", label: "Manage all agents", is_sensitive: true },
    Privilege { name: "roles.manage", label: "Make roles", is_sensitive: true },
    Privilege { name: "controllers.manage", label: "Manage controllers", is_sensitive: true },
    Privilege { name: "orgs.update", label: "Organisation settings", is_sensitive: true },
    Privilege {
        name: "company_sign_ins.manage",
        label: "Company sign-in and directory",
        is_sensitive: true,
    },
    Privilege { name: "billing.manage", label: "Billing", is_sensitive: true },
    Privilege {
        name: "orgs.export",
        label: "Download the organisation's data",
        is_sensitive: true,
    },
    Privilege {
        name: "orgs.delete",
        label: "Delete the organisation and undo that",
        is_sensitive: true,
    },
    Privilege { name: "orgs.stop", label: "Stop all agents and lift that", is_sensitive: true },
    Privilege {
        name: "privileges.grant",
        label: "Give sensitive privileges to others",
        is_sensitive: true,
    },
];

/// A role the app brings. It holds in every organisation, beside the roles an organisation makes.
pub struct AppRole {
    /// No organisation can give this name to a role of its own.
    pub name: &'static str,
    /// What the console calls it.
    pub label: &'static str,
    /// What its holders may do.
    pub privileges: Privileges,
    /// No agent can have it.
    pub is_for_people_only: bool,
}

/// The privileges of a role.
pub enum Privileges {
    /// All there are, those of later features included.
    Every,
    /// Those named.
    These(&'static [&'static str]),
}

/// Every role the app brings.
pub const ROLES: &[AppRole] = &[
    AppRole {
        name: "owner",
        label: "Owner",
        privileges: Privileges::Every,
        is_for_people_only: true,
    },
    AppRole {
        name: "member",
        label: "Member",
        privileges: Privileges::These(&["content.read", "content.write", "agents.add"]),
        is_for_people_only: false,
    },
    AppRole {
        name: "collaborator",
        label: "Collaborator",
        privileges: Privileges::These(&["content.read", "content.write"]),
        is_for_people_only: false,
    },
    AppRole {
        name: "read_only",
        label: "Read only",
        privileges: Privileges::These(&["content.read"]),
        is_for_people_only: false,
    },
];

/// The most members of an organisation, people and agents together.
pub const MEMBERS_PER_ORG: u32 = 1000;
/// The most roles an organisation makes itself.
pub const OWN_ROLES_PER_ORG: u32 = 20;
/// The most teams of an organisation.
pub const TEAMS_PER_ORG: u32 = 100;
/// The most levels of agents: an agent, its children, and theirs.
pub const AGENT_LEVELS: u32 = 3;
/// How long a sign-in counts as recent.
pub const RECENT_SIGN_IN_HOURS: u32 = 24;
/// After how many seconds the server gives a request up.
pub const REQUEST_SECONDS: u32 = 30;

/// What the key of an agent begins with, that of a session included.
pub const AGENT_KEY_PREFIX: &str = "cyb_agent_";
/// What the key of a controller begins with.
pub const RUNTIME_CONNECTION_KEY_PREFIX: &str = "cyb_rt_";

/// What an organisation can subscribe to. Without a plan it has every function and no limit but
/// [`MEMBERS_PER_ORG`].
pub struct Plan {
    /// What the subscription of an organisation names.
    pub name: &'static str,
    /// What it is for.
    pub purpose: &'static str,
    /// The name of its price at the payment provider.
    pub lookup_key: &'static str,
    /// How long an organisation can try it, once.
    pub trial_days: u32,
    /// The most people. Agents are not counted.
    pub people: u32,
}

/// Every plan.
pub const PLANS: &[Plan] = &[
    Plan {
        name: "test_small",
        purpose: "A small plan for tests, until there are prices.",
        lookup_key: "test_small_monthly",
        trial_days: 14,
        people: 5,
    },
    Plan {
        name: "test_large",
        purpose: "A large plan for tests, until there are prices.",
        lookup_key: "test_large_monthly",
        trial_days: 14,
        people: 50,
    },
];

/// A function the operator can close while the app runs, at the service for flags.
pub struct Flag {
    /// The function it closes.
    pub name: &'static str,
    /// What is closed while it is off, in one sentence.
    pub closes: &'static str,
    /// Counts until that service has answered once; after that its last answer does.
    pub is_on_by_default: bool,
}

/// Every flag.
pub const FLAGS: &[Flag] = &[
    Flag {
        name: "files",
        closes: "Nobody can upload a picture or logo; existing ones stay and can be removed.",
        is_on_by_default: true,
    },
    Flag {
        name: "search",
        closes: "Nobody can search the organisation, and the console does not offer it.",
        is_on_by_default: true,
    },
];
