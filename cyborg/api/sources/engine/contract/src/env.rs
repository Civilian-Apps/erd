//! Every environment variable. No program reads one that is not entered here.

mod others;
mod server;
mod sign_in_service;

/// A setting a program gets from outside.
pub struct Variable {
    /// Its name in the environment.
    pub name: &'static str,
    /// What it sets.
    pub purpose: &'static str,
    /// Who reads it.
    pub read_by: &'static [Reader],
    /// What holds when it is not set, and whether it is a secret.
    pub value: Value,
}

/// What reads a variable.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Reader {
    /// The server while it answers requests, and its commands.
    Server,
    /// Only the server's commands, migrations included. Each runs as a process of its own.
    Commands,
    /// The service that signs people in.
    SignInService,
    /// The server that hands out the pages of the console and of the public site.
    PageServer,
    /// The desktop app.
    Desktop,
    /// The program that runs an organisation's agents on a machine.
    Controller,
    /// The build. What it reads is fixed in what it makes.
    Build,
    /// The scripts that deploy the app and watch it.
    Operating,
    /// The tests.
    Tests,
}

/// What a variable holds. A secret is never printed, logged or committed, and has no default. A
/// variable that names the file of a key is not a secret itself. Explicit values are nonempty
/// Unicode scalar text, without trimming, normalization or repair.
pub enum Value {
    /// Without it, the program does not start.
    Required,
    /// Without it, this value counts.
    Default(&'static str),
    /// Without it, this number counts. Explicit values contain only ASCII decimal digits and
    /// represent 1 through `u32::MAX`, inclusive. Leading zeroes are allowed, with no digit-count
    /// ceiling. Anything else prevents startup.
    DefaultNumber(u32),
    /// Without it, the program works with the consequence given.
    Optional(&'static str),
    /// A secret without which the program does not start.
    Secret,
    /// A secret that we make ourselves. Without it, or with fewer Unicode scalar values than
    /// [`SHORTEST_SECRET`], the program does not start. Combining marks and line terminators count
    /// individually; an astral scalar counts once. No normalization is performed.
    LongSecret,
    /// Such secrets, each with its version: `2:<newest>,1:<older>`. Split entries at commas, then
    /// split each entry at its first colon. A version is one or more ASCII digits, with no numeric
    /// bound or uniqueness rule here; zero and leading zeroes are valid. Every secret meets
    /// `LongSecret`, with additional colons and line terminators retained as content. Empty
    /// entries and commas inside a secret are invalid. This validates syntax, not key rotation.
    LongSecrets,
    /// A secret without which the program works, with the consequence given.
    OptionalSecret(&'static str),
}

impl Value {
    /// Whether it must never be shown.
    pub fn is_secret(&self) -> bool {
        match self {
            Self::Secret | Self::LongSecret | Self::LongSecrets | Self::OptionalSecret(_) => true,
            Self::Required | Self::Default(_) | Self::DefaultNumber(_) | Self::Optional(_) => false,
        }
    }
}

/// The fewest Unicode scalar values in each secret that we make ourselves.
pub const SHORTEST_SECRET: usize = 32;

/// The hosts that name the machine itself. An app at any other address is hosted.
pub const THIS_MACHINE: &[&str] = &["localhost", "127.0.0.1", "[::1]"];

/// What a hosted app insists on, because anything else weakens a guard. Hosted is every server,
/// sign-in service and page server whose `BETTER_AUTH_URL` names anything but [`THIS_MACHINE`],
/// staging included, and every packaged desktop app. So nothing has to be set for the rules to
/// hold.
pub struct HostedRule {
    /// The variable.
    pub variable: &'static str,
    /// What must hold for it. The program that reads it does not start otherwise.
    pub must: Must,
}

/// What must hold for a variable.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Must {
    /// It has a value.
    BeSet,
    /// It has none.
    NotBeSet,
    /// It has this value, set or by default.
    Be(&'static str),
    /// It has a value, but not this one.
    NotBe(&'static str),
}

/// Every such rule.
pub const HOSTED_RULES: &[HostedRule] = &[
    HostedRule { variable: "CLIENT_IP_HEADER", must: Must::BeSet },
    HostedRule { variable: "BREACHED_PASSWORD_CHECK", must: Must::Be("true") },
    HostedRule { variable: "CYBORG_DESKTOP_DEV", must: Must::NotBeSet },
    // With any other value, libraries for Node.js relax their checks.
    HostedRule { variable: "NODE_ENV", must: Must::Be("production") },
    // The public test key with which the robot check lets everybody pass.
    HostedRule {
        variable: "TURNSTILE_SECRET_KEY",
        must: Must::NotBe("1x0000000000000000000000000000000AA"),
    },
];

/// What is set together or not at all. A program that finds only some of those it reads does not
/// start: it would send data away that nobody can delete again, or sell a plan and never hear of
/// the payment.
pub const SET_TOGETHER: &[&[&str]] = &[
    &["POSTHOG_PROJECT_TOKEN", "POSTHOG_HOST", "POSTHOG_ERASE_KEY"],
    &["STRIPE_SECRET_KEY", "STRIPE_WEBHOOK_SECRET"],
];

/// Every variable of the app.
pub fn variables() -> impl Iterator<Item = &'static Variable> {
    [
        server::VARIABLES,
        sign_in_service::VARIABLES,
        others::VARIABLES,
    ]
    .into_iter()
    .flatten()
}
