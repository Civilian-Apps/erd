//! What the pages, the desktop app and the controller read, what every program reads, and what
//! serves building, operating and testing.

use super::{Reader, Value, Variable};

/// Every program we run. The desktop app runs with other people, who set nothing for it.
const EVERY_PROGRAM: &[Reader] = &[
    Reader::Server,
    Reader::SignInService,
    Reader::PageServer,
    Reader::Controller,
];

pub(super) const VARIABLES: &[Variable] = &[
    Variable {
        name: "CONSOLE_HOST",
        purpose: "Where the server of the pages listens.",
        read_by: &[Reader::PageServer],
        value: Value::Default("127.0.0.1"),
    },
    Variable {
        name: "CONSOLE_PORT",
        purpose: "The port of the server of the pages.",
        read_by: &[Reader::PageServer],
        value: Value::DefaultNumber(8080),
    },
    Variable {
        name: "ENGINE_URL",
        purpose: "The address of the server.",
        read_by: &[Reader::PageServer, Reader::Controller],
        value: Value::Required,
    },
    Variable {
        name: "CYBORG_DESKTOP_DEV",
        purpose: "`1` lets the desktop app open an address on this machine.",
        read_by: &[Reader::Desktop],
        value: Value::Optional("It opens only the address it was built with."),
    },
    Variable {
        name: "ENGINE_ORG",
        purpose: "The organisation the controller works for.",
        read_by: &[Reader::Controller],
        value: Value::Required,
    },
    Variable {
        name: "CONNECTION_KEY_FILE",
        purpose: "The file with the controller's key. Only its owner can read it.",
        read_by: &[Reader::Controller],
        value: Value::Required,
    },
    Variable {
        name: "OMNIGENT_URL",
        purpose: "The address of Omnigent, which runs the sessions.",
        read_by: &[Reader::Controller],
        value: Value::Required,
    },
    Variable {
        name: "OMNIGENT_TOKENS_FILE",
        purpose: "The file in which Omnigent's own sign-in keeps its token fresh.",
        read_by: &[Reader::Controller],
        value: Value::Required,
    },
    Variable {
        name: "OMNIGENT_HOST_ID",
        purpose: "The machine in Omnigent on which agents run.",
        read_by: &[Reader::Controller],
        value: Value::Required,
    },
    Variable {
        name: "OMNIGENT_WORKSPACE",
        purpose: "The folder on that machine in which agents start.",
        read_by: &[Reader::Controller],
        value: Value::Required,
    },
    Variable {
        name: "REVISION",
        purpose: "The commit the program was built from.",
        read_by: EVERY_PROGRAM,
        value: Value::Default("dev"),
    },
    Variable {
        name: "RUST_LOG",
        purpose: "How much is logged.",
        read_by: &[Reader::Server, Reader::Controller],
        value: Value::Default("info"),
    },
    Variable {
        name: "OTEL_EXPORTER_OTLP_ENDPOINT",
        purpose: "Where traces are sent.",
        read_by: EVERY_PROGRAM,
        value: Value::Optional("No trace is sent."),
    },
    Variable {
        name: "OTEL_RESOURCE_ATTRIBUTES",
        purpose: "Names the environment in every trace.",
        read_by: EVERY_PROGRAM,
        value: Value::Optional("A trace names no environment."),
    },
    Variable {
        name: "PUBLIC_ADDRESS",
        purpose: "The address written into the pages of the public site.",
        read_by: &[Reader::Build],
        value: Value::Required,
    },
    Variable {
        name: "TURNSTILE_SITE_KEY",
        purpose: "Shows the robot check on the sign-up screen. It is public.",
        read_by: &[Reader::Build],
        value: Value::Required,
    },
    Variable {
        name: "POSTHOG_API_KEY",
        purpose: "Hands PostHog the maps that make an error readable.",
        read_by: &[Reader::Build],
        value: Value::OptionalSecret("Errors name places in the built code."),
    },
    Variable {
        name: "POSTHOG_PROJECT_ID",
        purpose: "The project at PostHog that gets those maps.",
        read_by: &[Reader::Build],
        value: Value::Optional("Errors name places in the built code."),
    },
    Variable {
        name: "ALERT_EMAIL",
        purpose: "Who gets the alerts.",
        read_by: &[Reader::Operating],
        value: Value::Required,
    },
    Variable {
        name: "GRAFANA_ADMIN_PASSWORD",
        purpose: "Opens the pages with logs and traces.",
        read_by: &[Reader::Operating],
        value: Value::Secret,
    },
    Variable {
        name: "DEPLOY_GITHUB_TOKEN_FILE",
        purpose: "The file with the token that fetches our images.",
        read_by: &[Reader::Operating],
        value: Value::Required,
    },
    Variable {
        name: "MAILPIT_URL",
        purpose: "The mailbox in which tests read the mails that were sent.",
        read_by: &[Reader::Tests],
        value: Value::Default("http://127.0.0.1:8025"),
    },
    Variable {
        name: "PGHOST",
        purpose: "Where tests find a database: a host, or the folder with its socket.",
        read_by: &[Reader::Tests],
        value: Value::Default("localhost"),
    },
    Variable {
        name: "SMOKE_URL",
        purpose: "The running app the smoke test visits.",
        read_by: &[Reader::Tests],
        value: Value::Optional("The browser tests start the app themselves."),
    },
    Variable {
        name: "NODE_ENV",
        purpose: "`production`, `development` or `test`. Libraries for Node.js read it.",
        read_by: &[Reader::SignInService, Reader::PageServer, Reader::Tests],
        value: Value::Required,
    },
];
