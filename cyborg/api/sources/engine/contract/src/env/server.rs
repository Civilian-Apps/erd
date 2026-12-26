//! What the server reads, alone or together with the sign-in service.

use super::{Reader, Value, Variable};

pub(super) const VARIABLES: &[Variable] = &[
    // Never given to the server that answers requests.
    Variable {
        name: "DATABASE_URL",
        purpose: "The database, as the owner of its tables, who sees every organisation.",
        read_by: &[Reader::Commands],
        value: Value::Secret,
    },
    Variable {
        name: "APP_DATABASE_URL",
        purpose: "The database, as a role that owns no table and sees one organisation at a time.",
        read_by: &[Reader::Server],
        value: Value::Secret,
    },
    Variable {
        name: "DATABASE_MAX_CONNECTIONS",
        purpose: "The most connections the server keeps open to the database.",
        read_by: &[Reader::Server],
        value: Value::DefaultNumber(10),
    },
    Variable {
        name: "SERVER_ADDR",
        purpose: "Where the server listens.",
        read_by: &[Reader::Server],
        value: Value::Default("127.0.0.1:3000"),
    },
    Variable {
        name: "SHUTDOWN_SECONDS",
        purpose: "How many seconds running requests get to finish when the server stops.",
        read_by: &[Reader::Server],
        value: Value::DefaultNumber(25),
    },
    Variable {
        name: "MCP_ALLOWED_HOSTS",
        purpose: "The host names the MCP server answers to, separated by commas.",
        read_by: &[Reader::Server],
        value: Value::Required,
    },
    Variable {
        name: "READS_PER_MINUTE",
        purpose: "The most reads from one address.",
        read_by: &[Reader::Server],
        value: Value::DefaultNumber(600),
    },
    Variable {
        name: "WRITES_PER_MINUTE",
        purpose: "The most other requests from one address. On the MCP server only refused \
                  credentials count.",
        read_by: &[Reader::Server],
        value: Value::DefaultNumber(120),
    },
    Variable {
        name: "CALLER_REQUESTS_PER_MINUTE",
        purpose: "The most requests with one credential. An agent and all below it count as one.",
        read_by: &[Reader::Server],
        value: Value::DefaultNumber(300),
    },
    Variable {
        name: "RISKY_CALLS_PER_MINUTE",
        purpose: "The most destructive and external calls by an agent and all below it.",
        read_by: &[Reader::Server],
        value: Value::DefaultNumber(20),
    },
    Variable {
        name: "FIELD_KEK_FILE",
        purpose: "The file with the main encryption key: 32 random bytes only its owner can read.",
        read_by: &[Reader::Server],
        value: Value::Required,
    },
    Variable {
        name: "FIELD_KEK_PREVIOUS_FILE",
        purpose: "The file with the main key before, while it is being replaced.",
        read_by: &[Reader::Server],
        value: Value::Optional("Only what the present main key sealed can be opened."),
    },
    Variable {
        name: "AUDIT_RETENTION_DAYS",
        purpose: "How many days the audit log keeps an entry.",
        read_by: &[Reader::Server],
        value: Value::DefaultNumber(365),
    },
    Variable {
        name: "ERASURES_FILE",
        purpose: "The list of what was erased, by which it is erased again after a restore.",
        read_by: &[Reader::Server],
        value: Value::Required,
    },
    Variable {
        name: "FILES_URL",
        purpose: "Where uploaded files are kept: a folder as `file:///…`, or a bucket as `s3://…`.",
        read_by: &[Reader::Server],
        value: Value::Required,
    },
    Variable {
        name: "GITHUB_APP_ID",
        purpose: "The number of our app at GitHub.",
        read_by: &[Reader::Server],
        value: Value::Optional("No organisation can connect GitHub."),
    },
    Variable {
        name: "GITHUB_APP_KEY_FILE",
        purpose: "The file with the private key of our app at GitHub.",
        read_by: &[Reader::Server],
        value: Value::Optional("No organisation can connect GitHub."),
    },
    Variable {
        name: "POSTHOG_FLAGS_KEY",
        purpose: "Reads the flags at PostHog.",
        read_by: &[Reader::Server],
        value: Value::OptionalSecret("Every flag has its default."),
    },
    Variable {
        name: "POSTHOG_ERASE_KEY",
        purpose: "Deletes at PostHog what is held of somebody.",
        read_by: &[Reader::Server],
        value: Value::OptionalSecret("Nothing is sent to PostHog."),
    },
    Variable {
        name: "AUTH_BRIDGE_URL",
        purpose: "Where the server asks the sign-in service to make and withdraw keys.",
        read_by: &[Reader::Server],
        value: Value::Required,
    },
    Variable {
        name: "AUTH_BRIDGE_SECRET",
        purpose: "Proves to the sign-in service that the server is asking.",
        read_by: &[Reader::Server, Reader::SignInService],
        value: Value::LongSecret,
    },
    Variable {
        name: "BETTER_AUTH_URL",
        purpose: "The address people open. Links in mails begin with it.",
        read_by: &[Reader::Server, Reader::SignInService, Reader::PageServer],
        value: Value::Required,
    },
    Variable {
        name: "CLIENT_IP_HEADER",
        purpose: "The header in which our own proxy names the address of a caller.",
        read_by: &[Reader::Server, Reader::SignInService],
        value: Value::Optional("The address of a caller is unknown, and no limit counts by it."),
    },
    Variable {
        name: "POSTHOG_PROJECT_TOKEN",
        purpose: "Names our project at PostHog when something is sent there. It is public.",
        // The desktop app gets this and the address from its build.
        read_by: &[Reader::Server, Reader::SignInService, Reader::Build],
        value: Value::Optional("Nothing is sent to PostHog."),
    },
    Variable {
        name: "POSTHOG_HOST",
        purpose: "The address of PostHog.",
        read_by: &[Reader::Server, Reader::SignInService, Reader::Build],
        value: Value::Optional("Nothing is sent to PostHog."),
    },
];
