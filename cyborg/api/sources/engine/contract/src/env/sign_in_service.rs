//! What only the sign-in service reads.

use super::{Reader, Value, Variable};

pub(super) const VARIABLES: &[Variable] = &[
    Variable {
        name: "BETTER_AUTH_SECRETS",
        purpose: "Sign sessions and seal values: `2:<newest>,1:<older>`. An older one only opens.",
        read_by: &[Reader::SignInService],
        value: Value::LongSecrets,
    },
    Variable {
        name: "REMOVAL_HASH_KEY",
        purpose: "Makes the fingerprints that recognise a removed person. It is never replaced.",
        read_by: &[Reader::SignInService],
        value: Value::LongSecret,
    },
    Variable {
        name: "AUTH_DATABASE_URL",
        purpose: "The database, as the role of the sign-in service.",
        read_by: &[Reader::SignInService],
        value: Value::Secret,
    },
    Variable {
        name: "AUTH_HOST",
        purpose: "Where the sign-in service listens.",
        read_by: &[Reader::SignInService],
        value: Value::Default("127.0.0.1"),
    },
    Variable {
        name: "AUTH_PORT",
        purpose: "The port of the sign-in service.",
        read_by: &[Reader::SignInService],
        value: Value::DefaultNumber(3100),
    },
    Variable {
        name: "AUTH_TRUSTED_ORIGINS",
        purpose: "The sites whose pages can call the sign-in service, separated by commas.",
        read_by: &[Reader::SignInService],
        value: Value::Required,
    },
    Variable {
        name: "AUTH_REQUEST_LIMIT",
        purpose: "The most requests from one address to one path without ten seconds of pause.",
        read_by: &[Reader::SignInService],
        value: Value::DefaultNumber(100),
    },
    Variable {
        name: "AUTH_BRIDGE_HOST",
        purpose: "Where the sign-in service listens for the server.",
        read_by: &[Reader::SignInService],
        value: Value::Default("127.0.0.1"),
    },
    Variable {
        name: "AUTH_BRIDGE_PORT",
        purpose: "The port on which it listens for the server.",
        read_by: &[Reader::SignInService],
        value: Value::DefaultNumber(3101),
    },
    Variable {
        name: "SMTP_URL",
        purpose: "The mail server, with the name and the password for it.",
        read_by: &[Reader::SignInService],
        value: Value::Secret,
    },
    Variable {
        name: "MAIL_FROM",
        purpose: "The sender of every mail.",
        read_by: &[Reader::SignInService],
        value: Value::Required,
    },
    Variable {
        name: "BREACHED_PASSWORD_CHECK",
        purpose: "Whether a new password is looked up among leaked ones.",
        read_by: &[Reader::SignInService],
        value: Value::Default("true"),
    },
    Variable {
        name: "GOOGLE_CLIENT_ID",
        purpose: "Names the app to Google when somebody signs in with it.",
        read_by: &[Reader::SignInService],
        value: Value::Optional("Nobody can sign in with Google."),
    },
    Variable {
        name: "GOOGLE_CLIENT_SECRET",
        purpose: "Proves to Google that the app is asking.",
        read_by: &[Reader::SignInService],
        value: Value::OptionalSecret("Nobody can sign in with Google."),
    },
    Variable {
        name: "GITHUB_CLIENT_ID",
        purpose: "Names the app to GitHub when somebody signs in with it.",
        read_by: &[Reader::SignInService],
        value: Value::Optional("Nobody can sign in with GitHub."),
    },
    Variable {
        name: "GITHUB_CLIENT_SECRET",
        purpose: "Proves to GitHub that the app is asking.",
        read_by: &[Reader::SignInService],
        value: Value::OptionalSecret("Nobody can sign in with GitHub."),
    },
    Variable {
        name: "MICROSOFT_CLIENT_ID",
        purpose: "Names the app to Microsoft when somebody signs in with it.",
        read_by: &[Reader::SignInService],
        value: Value::Optional("Nobody can sign in with Microsoft."),
    },
    Variable {
        name: "MICROSOFT_CLIENT_SECRET",
        purpose: "Proves to Microsoft that the app is asking.",
        read_by: &[Reader::SignInService],
        value: Value::OptionalSecret("Nobody can sign in with Microsoft."),
    },
    Variable {
        name: "TURNSTILE_SECRET_KEY",
        purpose: "Asks the robot check whether a person signs up.",
        read_by: &[Reader::SignInService],
        value: Value::Secret,
    },
    Variable {
        name: "STRIPE_SECRET_KEY",
        purpose: "Our account at Stripe.",
        read_by: &[Reader::SignInService],
        value: Value::OptionalSecret("Nobody can buy a plan."),
    },
    Variable {
        name: "STRIPE_WEBHOOK_SECRET",
        purpose: "Proves that a message comes from Stripe.",
        read_by: &[Reader::SignInService],
        value: Value::OptionalSecret("Nobody can buy a plan."),
    },
];
