//! Every operation of the API: its name, what it does, its address, who may call it and what it
//! writes. Its input, output, texts and error codes are with the code that carries it out.

mod auth;
mod modules;
mod orgs;
mod work;

pub use work::{
    ClaimedDispatch, Dispatch, DispatchPage, DispatchReport, SessionExitReason, SessionStatus,
    SessionStopReason,
};

/// Maximum characters in an object identifier in an API path. Entity and custom-role identifiers
/// use the UUID's hyphenated form. An operation addressing a built-in role may use its declared
/// name instead; every such name must fit this same bound. This is not a bound for request bodies.
pub const PATH_ID_MAX_LENGTH: usize = uuid::fmt::Hyphenated::LENGTH;

/// One thing a caller can ask for.
pub struct Operation {
    /// `<service>.<verb>`, as in `roles.create`.
    pub name: &'static str,
    /// What it does for the caller, in one sentence.
    pub does: &'static str,
    /// Follows from the name: `list` and `get` read the service's own address, `create`, `update`
    /// and `delete` change it, and any other verb is the last part of the path. An `{id}` in the
    /// path is that of one of the service's own objects, under [`PATH_ID_MAX_LENGTH`]; anything
    /// else the operation concerns is named in the input. Built-in roles use their declared name;
    /// custom roles use their UUID, not their editable name.
    pub address: Address,
    /// Who can call it at all. Empty means everybody, signed in or not.
    pub callers: &'static [Caller],
    /// What such a caller needs. It is asked before anything is done; what else depends on the
    /// input, the service asks.
    pub may: May,
    /// How it saves its change and the entry in the audit log.
    pub writes: Writes,
}

/// The method and the path of an operation.
pub enum Address {
    /// Reads.
    Get(&'static str),
    /// Creates or acts; or reads what is too private for an address.
    Post(&'static str),
    /// Changes the fields sent.
    Patch(&'static str),
    /// Deletes.
    Delete(&'static str),
}

/// The kinds of caller.
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Caller {
    /// Somebody who has signed in.
    Person,
    /// An agent, with a key of its own or with that of a session.
    Agent,
    /// The program that runs an organisation's agents on a machine, with its own key.
    Controller,
}

const PEOPLE: &[Caller] = &[Caller::Person];
const AGENTS: &[Caller] = &[Caller::Agent];
const PEOPLE_AND_AGENTS: &[Caller] = &[Caller::Person, Caller::Agent];
const CONTROLLERS: &[Caller] = &[Caller::Controller];
/// Nobody is asked who they are.
const ANYONE: &[Caller] = &[];

/// What a caller needs. Whoever relies on a sensitive privilege must also have signed in within the
/// last [`RECENT_SIGN_IN_HOURS`](crate::architecture::RECENT_SIGN_IN_HOURS), unless the entry says
/// otherwise.
pub enum May {
    /// A privilege, by its name.
    Privilege(&'static str),
    /// Nothing: the caller reaches only what is theirs.
    Own,
    /// To manage the agent concerned, as its sponsor or its parent; or else the named privilege.
    /// The agent is the one in the path, or the one that the input, the key or the session named
    /// there belongs to; it is looked up first.
    ManagesAgentOr(&'static str),
    /// To be the controller concerned.
    Controller,
    /// Nothing: everybody may, signed in or not.
    Public,
    /// This, and a recent sign-in in any case.
    AfterRecentSignIn(&'static May),
    /// This, and never a recent sign-in, because the operation stops something.
    WithoutRecentSignIn(&'static May),
}

/// How an operation saves what it does.
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Writes {
    /// It changes nothing.
    Nothing,
    /// Change and entry are saved together, or neither is.
    InOneTransaction,
    /// The change is made by the sign-in service or outside. An entry is saved before it and one
    /// after it, and a repeat finishes what was interrupted.
    InThreeSteps,
}

/// The MCP server of one organisation. Every tool is called there.
pub const MCP_SERVER: &str = "/mcp/o/{id}";

/// The sign-in library's own addresses, all in one entry. The sign-in service lists those that are
/// open and refuses the rest.
pub const SIGN_IN_LIBRARY: &str = "/api/auth/*";

/// Every operation of the app.
pub fn operations() -> impl Iterator<Item = &'static Operation> {
    [
        auth::OPERATIONS,
        orgs::OPERATIONS,
        modules::OPERATIONS,
        work::OPERATIONS,
    ]
    .into_iter()
    .flatten()
}
