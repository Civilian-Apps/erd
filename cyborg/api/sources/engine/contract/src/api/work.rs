//! Agent sessions, and the messages between the server and a controller about them.

use super::{Address, CONTROLLERS, May, Operation, PEOPLE, PEOPLE_AND_AGENTS, Writes};
use garde::Validate;
use schemars::JsonSchema;
use serde::{Deserialize, Serialize};
use time::OffsetDateTime;
use uuid::Uuid;

pub(super) const OPERATIONS: &[Operation] = &[
    Operation {
        name: "sessions.list",
        does: "Lists the sessions of agents and how far each has come.",
        address: Address::Get("/api/v1/sessions"),
        callers: PEOPLE_AND_AGENTS,
        may: May::Privilege("content.read"),
        writes: Writes::Nothing,
    },
    Operation {
        name: "sessions.start",
        does: "Starts an agent with a task on one of the organisation's controllers.",
        address: Address::Post("/api/v1/sessions/start"),
        callers: PEOPLE,
        may: May::Privilege("content.write"),
        writes: Writes::InOneTransaction,
    },
    Operation {
        name: "sessions.stop",
        does: "Stops a session; its key is refused at once, even if the controller cannot be \
               reached.",
        address: Address::Post("/api/v1/sessions/{id}/stop"),
        callers: PEOPLE_AND_AGENTS,
        may: May::WithoutRecentSignIn(&May::ManagesAgentOr("content.write")),
        writes: Writes::InOneTransaction,
    },
    Operation {
        name: "dispatches.list",
        does: "Lists the sessions the calling controller is to start or has started, and which it \
               must end.",
        address: Address::Get("/api/v1/dispatches"),
        callers: CONTROLLERS,
        may: May::Controller,
        writes: Writes::Nothing,
    },
    Operation {
        name: "dispatches.claim",
        does: "Gives the calling controller a session with a new key; the session's earlier keys \
               stop working.",
        address: Address::Post("/api/v1/dispatches/{id}/claim"),
        callers: CONTROLLERS,
        may: May::Controller,
        writes: Writes::InThreeSteps,
    },
    Operation {
        name: "dispatches.report",
        does: "Records that a session has started or ended on the controller's machine.",
        address: Address::Post("/api/v1/dispatches/{id}/report"),
        callers: CONTROLLERS,
        may: May::Controller,
        writes: Writes::InOneTransaction,
    },
];

/// What `dispatches.list` answers: the sessions given to the controller that have not ended, the
/// oldest first.
#[derive(PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub struct DispatchPage {
    /// At most as many as a page of any list holds.
    pub items: Vec<Dispatch>,
    /// Asks for the next page; empty on the last one.
    pub next_cursor: Option<String>,
}

/// One session, as its controller sees it. It cannot be printed, so that no log gets the task.
#[derive(PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
pub struct Dispatch {
    /// The session's ID.
    pub id: Uuid,
    /// How far it has come.
    pub status: SessionStatus,
    /// The task, the one message the agent is given.
    pub prompt: String,
    /// When the session is stopped at the latest; its key ends then.
    #[serde(with = "time::serde::rfc3339")]
    #[schemars(with = "String", extend("format" = "date-time"))]
    pub deadline_at: OffsetDateTime,
    /// The launcher's own ID of the session, once the controller has reported it.
    pub session_ref: Option<String>,
    /// Why the controller must end the session now; empty while it may run.
    pub stop: Option<SessionStopReason>,
}

/// A session's place in its life. It only moves forward.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "snake_case")]
pub enum SessionStatus {
    /// Given to a controller.
    Dispatched,
    /// Claimed by it.
    Launching,
    /// Known to the launcher.
    Running,
    /// Its key opens nothing any more.
    Ended,
}

/// How a session ended. It says nothing about the work.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "snake_case")]
pub enum SessionExitReason {
    /// The agent answered.
    Finished,
    /// By a person, or because somebody it depends on no longer stands.
    StoppedByPerson,
    /// By the stop of the whole organisation.
    StoppedByOrg,
    /// By its deadline.
    StoppedAtLimit,
    /// The launcher made no session of it.
    FailedToStart,
    /// It broke off after it had started.
    Failed,
    /// Nobody can say whether the agent got its task, so it is never sent again.
    OutcomeUnknown,
}

/// Why a session is stopped. Each is also a way in which it can have ended.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize, JsonSchema)]
#[serde(rename_all = "snake_case")]
pub enum SessionStopReason {
    /// By a person, or because somebody it depends on no longer stands.
    StoppedByPerson,
    /// By the stop of the whole organisation.
    StoppedByOrg,
    /// By its deadline.
    StoppedAtLimit,
}

/// What `dispatches.claim` answers, once. It cannot be printed, so that no log gets the key.
#[derive(Serialize, Deserialize, JsonSchema)]
pub struct ClaimedDispatch {
    /// The session's key, with which the agent calls the MCP server.
    pub key: String,
}

/// What a controller sends to `dispatches.report`. A repeat changes nothing.
#[derive(Debug, PartialEq, Eq, Serialize, Deserialize, JsonSchema, Validate)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum DispatchReport {
    /// The launcher has made the session.
    Started {
        /// The launcher's own ID of it.
        #[garde(length(min = 1, max = 200))]
        session_ref: String,
    },
    /// The session is over.
    Ended {
        /// How it ended.
        #[garde(skip)]
        exit_reason: SessionExitReason,
    },
}

/// What the contract and the database both list.
#[cfg(test)]
mod tests {
    use super::{SessionExitReason, SessionStatus};
    use schemars::{JsonSchema, schema_for};

    const DATABASE: &str = include_str!("../../schema.sql");

    /// The list as an array of SQL, with the ending that follows each word.
    fn array<T: JsonSchema>(ending: &str) -> String {
        let schema = schema_for!(T);
        let words: Vec<_> = schema.as_value()["oneOf"]
            .as_array()
            .unwrap()
            .iter()
            .map(|word| format!("'{}'{ending}", word["const"].as_str().unwrap()))
            .collect();
        format!("[{}]", words.join(", "))
    }

    #[test]
    fn a_session_has_the_same_states_and_ends_in_both() {
        for expected in [
            format!("(status = ANY (ARRAY{}))", array::<SessionStatus>("::text")),
            format!(
                "(exit_reason = ANY (ARRAY{}))",
                array::<SessionExitReason>("::text")
            ),
            // The guard also knows their order.
            format!(
                "states constant text[] := array{};",
                array::<SessionStatus>("")
            ),
        ] {
            assert!(DATABASE.contains(&expected), "{expected}");
        }
    }
}
