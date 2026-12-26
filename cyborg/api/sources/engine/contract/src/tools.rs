//! Every tool of the MCP server. Its input and output are with the code that carries it out.

/// One tool an agent can call.
pub struct Tool {
    /// `<service>_<act>`, with the act `read`, `write` or a word of its own.
    pub name: &'static str,
    /// What it does, in one sentence for the agent. To every tool that does more than read, the
    /// server adds what happens when the same change is sent twice.
    pub does: &'static str,
    /// The service it calls, the same one an operation of the API calls.
    pub service: &'static str,
    /// The worst a call can do.
    pub risk: Risk,
    /// The privilege it relies on, if any.
    pub privilege: Option<&'static str>,
    /// Whether it must be given to an agent, or to its role, before the agent may use it.
    pub grant: Grant,
}

/// How far a tool reaches.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Risk {
    /// It changes nothing.
    Read,
    /// It changes something in the app.
    Write,
    /// It cannot be undone.
    Destructive,
    /// It reaches a system outside the app.
    External,
}

/// How an agent comes by a tool.
pub enum Grant {
    /// Somebody gives it to the agent or to its role.
    Needed,
    /// Every agent has it, for the reason given.
    NotNeeded(&'static str),
}

/// The most letters in a name. Programs put the name of the server before it, and some take no more
/// than 64 in all.
pub const LONGEST_NAME: usize = 48;

/// Every tool of the app.
pub const TOOLS: &[Tool] = &[
    // Its name says "self" and not "agents", because it never shows another agent.
    Tool {
        name: "self_read",
        does: "Shows the calling agent who it is, what it may do, its tools, its sponsors and the \
               agents below it.",
        service: "agents",
        risk: Risk::Read,
        privilege: None,
        grant: Grant::NotNeeded("It shows an agent only itself."),
    },
    Tool {
        name: "agents_create",
        does: "Creates an agent below the calling one and returns its key, once.",
        service: "agents",
        risk: Risk::Write,
        privilege: Some("agents.add"),
        grant: Grant::NotNeeded("It only carries out the privilege."),
    },
];
