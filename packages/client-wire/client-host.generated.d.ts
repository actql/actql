// Generated from the registered Client–Host machine contract.
// Run: node scripts/generate-client-host-wire.mjs --write
export declare const checkReasonSchemaCid: string;
export declare const checkOutcomeSchemaCid: string;
export declare const checkOutcomeProtocol: Readonly<{
    version: "actql-check-outcome/0.1";
    reasonSchemaCid: string;
    outcomeSchemaCid: string;
    outcomes: readonly ("unavailable" | "failed" | "completed")[];
}>;
export declare const runStateProtocol: Readonly<{
    version: "actql-run-state/0.1";
    statuses: readonly ("waiting_checkpoint" | "resuming" | "preparing" | "cancelled" | "failed" | "running" | "needs_reconciliation" | "succeeded")[];
}>;
export type ClientHostOperation = "connect" | "submit" | "submit-intent" | "submit-named-intent" | "restart-intent" | "lookup-submission" | "check" | "plan" | "static-explanation" | "inspect-run" | "attach" | "lookup-request" | "status" | "wait" | "cancel" | "lookup-cancellation" | "resume-run" | "lookup-control-operation" | "reconcile" | "read" | "result-describe" | "delivery-attempt" | "checkpoints" | "checkpoint-review" | "resolve" | "cancel-request" | "resources" | "resource-inspect" | "resource-peek" | "owner-observations" | "run-plan" | "run-explanation" | "run-explanation-context" | "run-sample";
export type WireValueContractShape = Readonly<{
    type: "decimal";
    nullable: boolean;
    precision: number;
    scale: number;
}> | Readonly<{
    type: "string";
    nullable: boolean;
    min_length?: number;
    max_codepoints?: number;
    max_utf8_bytes?: number;
    enum?: readonly string[];
}> | Readonly<{
    type: "number" | "boolean" | "timestamp" | "date" | "json";
    nullable: boolean;
}> | Readonly<{
    type: "array";
    nullable: boolean;
    items: WireValueContractShape;
    max_items?: number;
}> | Readonly<{
    type: "object";
    nullable: boolean;
    additional_properties: false;
    fields: Readonly<Record<string, WireValueContractShape>>;
}> | Readonly<{
    type: "vector";
    nullable: boolean;
    dimensions: number;
    element_type: "f32";
}> | Readonly<{
    type: "resource_ref";
    nullable: boolean;
    resource_kind: string;
}> | Readonly<{
    type: "content_ref";
    nullable: boolean;
    media_type?: string;
}> | Readonly<{
    type: "int64";
    nullable: boolean;
}> | Readonly<{
    type: "bytes";
    nullable: boolean;
}>;
export type WireSubmissionEpochShape = Readonly<{
    version: "actql-submission-epoch/0.1";
    authorityScopeCid: string;
    epochNonce: string;
    notBefore: number;
    expiresAt: number;
    authenticator: string;
}>;
export type WireSubmissionRefShape = Readonly<{
    epoch: Readonly<{
        version: "actql-submission-epoch/0.1";
        authorityScopeCid: string;
        epochNonce: string;
        notBefore: number;
        expiresAt: number;
        authenticator: string;
    }>;
    nonce: string;
}>;
export type WireSubmissionOutcomeShape = Readonly<{
    kind: "ready";
    submissionRef: Readonly<{
        epoch: Readonly<{
            version: "actql-submission-epoch/0.1";
            authorityScopeCid: string;
            epochNonce: string;
            notBefore: number;
            expiresAt: number;
            authenticator: string;
        }>;
        nonce: string;
    }>;
    intentCid: string;
    admission: Readonly<{
        ref: Readonly<{
            namespaceId: string;
            authorityScopeCid: string;
            runDefinitionCid: string;
        }>;
        durability: "volatile" | "durable";
        revision: number;
    }>;
    unresolvedHistory?: Readonly<{
        submissionRef: Readonly<{
            epoch: Readonly<{
                version: "actql-submission-epoch/0.1";
                authorityScopeCid: string;
                epochNonce: string;
                notBefore: number;
                expiresAt: number;
                authenticator: string;
            }>;
            nonce: string;
        }>;
        acknowledgement: "possible_prior_execution_and_effects";
    }>;
}> | Readonly<{
    kind: "held";
    submissionRef: Readonly<{
        epoch: Readonly<{
            version: "actql-submission-epoch/0.1";
            authorityScopeCid: string;
            epochNonce: string;
            notBefore: number;
            expiresAt: number;
            authenticator: string;
        }>;
        nonce: string;
    }>;
    intentCid: string;
    held: Readonly<{
        kind: "held";
        requestId: string;
        prepareAttemptId: string;
        state: "waiting_checkpoint" | "resuming" | "ended";
        durability: "durable";
        lookupExpiresAt: string;
        checkpoint?: Readonly<{
            checkpointId: string;
            checkpointCid: string;
            kind: "run_scope" | "read_access" | "data_egress" | "cost_scope" | "effect_set";
            expiresAt: string;
        }>;
        endReason?: string;
        terminalErrorCode?: string;
    }>;
    unresolvedHistory?: Readonly<{
        submissionRef: Readonly<{
            epoch: Readonly<{
                version: "actql-submission-epoch/0.1";
                authorityScopeCid: string;
                epochNonce: string;
                notBefore: number;
                expiresAt: number;
                authenticator: string;
            }>;
            nonce: string;
        }>;
        acknowledgement: "possible_prior_execution_and_effects";
    }>;
}> | Readonly<{
    kind: "preparing";
    submissionRef: Readonly<{
        epoch: Readonly<{
            version: "actql-submission-epoch/0.1";
            authorityScopeCid: string;
            epochNonce: string;
            notBefore: number;
            expiresAt: number;
            authenticator: string;
        }>;
        nonce: string;
    }>;
    intentCid: string;
    unresolvedHistory?: Readonly<{
        submissionRef: Readonly<{
            epoch: Readonly<{
                version: "actql-submission-epoch/0.1";
                authorityScopeCid: string;
                epochNonce: string;
                notBefore: number;
                expiresAt: number;
                authenticator: string;
            }>;
            nonce: string;
        }>;
        acknowledgement: "possible_prior_execution_and_effects";
    }>;
}> | Readonly<{
    kind: "not_accepted";
    submissionRef: Readonly<{
        epoch: Readonly<{
            version: "actql-submission-epoch/0.1";
            authorityScopeCid: string;
            epochNonce: string;
            notBefore: number;
            expiresAt: number;
            authenticator: string;
        }>;
        nonce: string;
    }>;
    intentCid: string;
    checkObservation?: (WireCheckOutcomeShape) & (Readonly<{
        report?: Readonly<{
            scope?: Readonly<{
                kind?: "bound_input";
            }>;
        }>;
        partial_report?: Readonly<{
            scope?: Readonly<{
                kind?: "bound_input";
            }>;
        }>;
    }>);
    problem: Readonly<{
        code: string;
        classification: "invalid_input" | "requirements" | "implementation_limit" | "authorization" | "operation_failed";
    }>;
    unresolvedHistory?: Readonly<{
        submissionRef: Readonly<{
            epoch: Readonly<{
                version: "actql-submission-epoch/0.1";
                authorityScopeCid: string;
                epochNonce: string;
                notBefore: number;
                expiresAt: number;
                authenticator: string;
            }>;
            nonce: string;
        }>;
        acknowledgement: "possible_prior_execution_and_effects";
    }>;
}> | Readonly<{
    kind: "preparation_failed";
    submissionRef: Readonly<{
        epoch: Readonly<{
            version: "actql-submission-epoch/0.1";
            authorityScopeCid: string;
            epochNonce: string;
            notBefore: number;
            expiresAt: number;
            authenticator: string;
        }>;
        nonce: string;
    }>;
    intentCid: string;
    checkObservation?: (WireCheckOutcomeShape) & (Readonly<{
        report?: Readonly<{
            scope?: Readonly<{
                kind?: "bound_input";
            }>;
        }>;
        partial_report?: Readonly<{
            scope?: Readonly<{
                kind?: "bound_input";
            }>;
        }>;
    }>);
    problem: Readonly<{
        code: string;
        classification: "invalid_input" | "requirements" | "implementation_limit" | "authorization" | "operation_failed";
    }>;
    unresolvedHistory?: Readonly<{
        submissionRef: Readonly<{
            epoch: Readonly<{
                version: "actql-submission-epoch/0.1";
                authorityScopeCid: string;
                epochNonce: string;
                notBefore: number;
                expiresAt: number;
                authenticator: string;
            }>;
            nonce: string;
        }>;
        acknowledgement: "possible_prior_execution_and_effects";
    }>;
}>;
export type WireSubmissionLookupShape = Readonly<{
    kind: "ready";
    submissionRef: Readonly<{
        epoch: Readonly<{
            version: "actql-submission-epoch/0.1";
            authorityScopeCid: string;
            epochNonce: string;
            notBefore: number;
            expiresAt: number;
            authenticator: string;
        }>;
        nonce: string;
    }>;
    intentCid: string;
    admission: Readonly<{
        ref: Readonly<{
            namespaceId: string;
            authorityScopeCid: string;
            runDefinitionCid: string;
        }>;
        durability: "volatile" | "durable";
        revision: number;
    }>;
    unresolvedHistory?: Readonly<{
        submissionRef: Readonly<{
            epoch: Readonly<{
                version: "actql-submission-epoch/0.1";
                authorityScopeCid: string;
                epochNonce: string;
                notBefore: number;
                expiresAt: number;
                authenticator: string;
            }>;
            nonce: string;
        }>;
        acknowledgement: "possible_prior_execution_and_effects";
    }>;
}> | Readonly<{
    kind: "held";
    submissionRef: Readonly<{
        epoch: Readonly<{
            version: "actql-submission-epoch/0.1";
            authorityScopeCid: string;
            epochNonce: string;
            notBefore: number;
            expiresAt: number;
            authenticator: string;
        }>;
        nonce: string;
    }>;
    intentCid: string;
    held: Readonly<{
        kind: "held";
        requestId: string;
        prepareAttemptId: string;
        state: "waiting_checkpoint" | "resuming" | "ended";
        durability: "durable";
        lookupExpiresAt: string;
        checkpoint?: Readonly<{
            checkpointId: string;
            checkpointCid: string;
            kind: "run_scope" | "read_access" | "data_egress" | "cost_scope" | "effect_set";
            expiresAt: string;
        }>;
        endReason?: string;
        terminalErrorCode?: string;
    }>;
    unresolvedHistory?: Readonly<{
        submissionRef: Readonly<{
            epoch: Readonly<{
                version: "actql-submission-epoch/0.1";
                authorityScopeCid: string;
                epochNonce: string;
                notBefore: number;
                expiresAt: number;
                authenticator: string;
            }>;
            nonce: string;
        }>;
        acknowledgement: "possible_prior_execution_and_effects";
    }>;
}> | Readonly<{
    kind: "preparing";
    submissionRef: Readonly<{
        epoch: Readonly<{
            version: "actql-submission-epoch/0.1";
            authorityScopeCid: string;
            epochNonce: string;
            notBefore: number;
            expiresAt: number;
            authenticator: string;
        }>;
        nonce: string;
    }>;
    intentCid: string;
    unresolvedHistory?: Readonly<{
        submissionRef: Readonly<{
            epoch: Readonly<{
                version: "actql-submission-epoch/0.1";
                authorityScopeCid: string;
                epochNonce: string;
                notBefore: number;
                expiresAt: number;
                authenticator: string;
            }>;
            nonce: string;
        }>;
        acknowledgement: "possible_prior_execution_and_effects";
    }>;
}> | Readonly<{
    kind: "not_accepted";
    submissionRef: Readonly<{
        epoch: Readonly<{
            version: "actql-submission-epoch/0.1";
            authorityScopeCid: string;
            epochNonce: string;
            notBefore: number;
            expiresAt: number;
            authenticator: string;
        }>;
        nonce: string;
    }>;
    intentCid: string;
    problem: Readonly<{
        code: string;
        classification: "invalid_input" | "requirements" | "implementation_limit" | "authorization" | "operation_failed";
    }>;
    unresolvedHistory?: Readonly<{
        submissionRef: Readonly<{
            epoch: Readonly<{
                version: "actql-submission-epoch/0.1";
                authorityScopeCid: string;
                epochNonce: string;
                notBefore: number;
                expiresAt: number;
                authenticator: string;
            }>;
            nonce: string;
        }>;
        acknowledgement: "possible_prior_execution_and_effects";
    }>;
}> | Readonly<{
    kind: "preparation_failed";
    submissionRef: Readonly<{
        epoch: Readonly<{
            version: "actql-submission-epoch/0.1";
            authorityScopeCid: string;
            epochNonce: string;
            notBefore: number;
            expiresAt: number;
            authenticator: string;
        }>;
        nonce: string;
    }>;
    intentCid: string;
    problem: Readonly<{
        code: string;
        classification: "invalid_input" | "requirements" | "implementation_limit" | "authorization" | "operation_failed";
    }>;
    unresolvedHistory?: Readonly<{
        submissionRef: Readonly<{
            epoch: Readonly<{
                version: "actql-submission-epoch/0.1";
                authorityScopeCid: string;
                epochNonce: string;
                notBefore: number;
                expiresAt: number;
                authenticator: string;
            }>;
            nonce: string;
        }>;
        acknowledgement: "possible_prior_execution_and_effects";
    }>;
}> | Readonly<{
    kind: "unresolvable";
    submissionRef: Readonly<{
        epoch: Readonly<{
            version: "actql-submission-epoch/0.1";
            authorityScopeCid: string;
            epochNonce: string;
            notBefore: number;
            expiresAt: number;
            authenticator: string;
        }>;
        nonce: string;
    }>;
    problem: Readonly<{
        code: string;
    }>;
    unresolvedHistory?: Readonly<{
        submissionRef: Readonly<{
            epoch: Readonly<{
                version: "actql-submission-epoch/0.1";
                authorityScopeCid: string;
                epochNonce: string;
                notBefore: number;
                expiresAt: number;
                authenticator: string;
            }>;
            nonce: string;
        }>;
        acknowledgement: "possible_prior_execution_and_effects";
    }>;
}>;
export type WireSubmissionRestartShape = Readonly<{
    submissionRef: Readonly<{
        epoch: Readonly<{
            version: "actql-submission-epoch/0.1";
            authorityScopeCid: string;
            epochNonce: string;
            notBefore: number;
            expiresAt: number;
            authenticator: string;
        }>;
        nonce: string;
    }>;
    acknowledgement: "possible_prior_execution_and_effects";
}>;
export type WireSubmissionAttemptShape = Readonly<{
    kind: "recorded" | "already_satisfied";
    attemptRef: Readonly<{
        operation: "submit";
        attemptId: string;
    }>;
    outcome: Readonly<{
        kind: "ready";
        submissionRef: Readonly<{
            epoch: Readonly<{
                version: "actql-submission-epoch/0.1";
                authorityScopeCid: string;
                epochNonce: string;
                notBefore: number;
                expiresAt: number;
                authenticator: string;
            }>;
            nonce: string;
        }>;
        intentCid: string;
        admission: Readonly<{
            ref: Readonly<{
                namespaceId: string;
                authorityScopeCid: string;
                runDefinitionCid: string;
            }>;
            durability: "volatile" | "durable";
            revision: number;
        }>;
        unresolvedHistory?: Readonly<{
            submissionRef: Readonly<{
                epoch: Readonly<{
                    version: "actql-submission-epoch/0.1";
                    authorityScopeCid: string;
                    epochNonce: string;
                    notBefore: number;
                    expiresAt: number;
                    authenticator: string;
                }>;
                nonce: string;
            }>;
            acknowledgement: "possible_prior_execution_and_effects";
        }>;
    }> | Readonly<{
        kind: "held";
        submissionRef: Readonly<{
            epoch: Readonly<{
                version: "actql-submission-epoch/0.1";
                authorityScopeCid: string;
                epochNonce: string;
                notBefore: number;
                expiresAt: number;
                authenticator: string;
            }>;
            nonce: string;
        }>;
        intentCid: string;
        held: Readonly<{
            kind: "held";
            requestId: string;
            prepareAttemptId: string;
            state: "waiting_checkpoint" | "resuming" | "ended";
            durability: "durable";
            lookupExpiresAt: string;
            checkpoint?: Readonly<{
                checkpointId: string;
                checkpointCid: string;
                kind: "run_scope" | "read_access" | "data_egress" | "cost_scope" | "effect_set";
                expiresAt: string;
            }>;
            endReason?: string;
            terminalErrorCode?: string;
        }>;
        unresolvedHistory?: Readonly<{
            submissionRef: Readonly<{
                epoch: Readonly<{
                    version: "actql-submission-epoch/0.1";
                    authorityScopeCid: string;
                    epochNonce: string;
                    notBefore: number;
                    expiresAt: number;
                    authenticator: string;
                }>;
                nonce: string;
            }>;
            acknowledgement: "possible_prior_execution_and_effects";
        }>;
    }> | Readonly<{
        kind: "preparing";
        submissionRef: Readonly<{
            epoch: Readonly<{
                version: "actql-submission-epoch/0.1";
                authorityScopeCid: string;
                epochNonce: string;
                notBefore: number;
                expiresAt: number;
                authenticator: string;
            }>;
            nonce: string;
        }>;
        intentCid: string;
        unresolvedHistory?: Readonly<{
            submissionRef: Readonly<{
                epoch: Readonly<{
                    version: "actql-submission-epoch/0.1";
                    authorityScopeCid: string;
                    epochNonce: string;
                    notBefore: number;
                    expiresAt: number;
                    authenticator: string;
                }>;
                nonce: string;
            }>;
            acknowledgement: "possible_prior_execution_and_effects";
        }>;
    }> | Readonly<{
        kind: "not_accepted";
        submissionRef: Readonly<{
            epoch: Readonly<{
                version: "actql-submission-epoch/0.1";
                authorityScopeCid: string;
                epochNonce: string;
                notBefore: number;
                expiresAt: number;
                authenticator: string;
            }>;
            nonce: string;
        }>;
        intentCid: string;
        checkObservation?: (WireCheckOutcomeShape) & (Readonly<{
            report?: Readonly<{
                scope?: Readonly<{
                    kind?: "bound_input";
                }>;
            }>;
            partial_report?: Readonly<{
                scope?: Readonly<{
                    kind?: "bound_input";
                }>;
            }>;
        }>);
        problem: Readonly<{
            code: string;
            classification: "invalid_input" | "requirements" | "implementation_limit" | "authorization" | "operation_failed";
        }>;
        unresolvedHistory?: Readonly<{
            submissionRef: Readonly<{
                epoch: Readonly<{
                    version: "actql-submission-epoch/0.1";
                    authorityScopeCid: string;
                    epochNonce: string;
                    notBefore: number;
                    expiresAt: number;
                    authenticator: string;
                }>;
                nonce: string;
            }>;
            acknowledgement: "possible_prior_execution_and_effects";
        }>;
    }> | Readonly<{
        kind: "preparation_failed";
        submissionRef: Readonly<{
            epoch: Readonly<{
                version: "actql-submission-epoch/0.1";
                authorityScopeCid: string;
                epochNonce: string;
                notBefore: number;
                expiresAt: number;
                authenticator: string;
            }>;
            nonce: string;
        }>;
        intentCid: string;
        checkObservation?: (WireCheckOutcomeShape) & (Readonly<{
            report?: Readonly<{
                scope?: Readonly<{
                    kind?: "bound_input";
                }>;
            }>;
            partial_report?: Readonly<{
                scope?: Readonly<{
                    kind?: "bound_input";
                }>;
            }>;
        }>);
        problem: Readonly<{
            code: string;
            classification: "invalid_input" | "requirements" | "implementation_limit" | "authorization" | "operation_failed";
        }>;
        unresolvedHistory?: Readonly<{
            submissionRef: Readonly<{
                epoch: Readonly<{
                    version: "actql-submission-epoch/0.1";
                    authorityScopeCid: string;
                    epochNonce: string;
                    notBefore: number;
                    expiresAt: number;
                    authenticator: string;
                }>;
                nonce: string;
            }>;
            acknowledgement: "possible_prior_execution_and_effects";
        }>;
    }>;
}> | Readonly<{
    kind: "refused";
    attemptRef: Readonly<{
        operation: "submit";
        attemptId: string;
    }>;
    guarantee: "attempt_uncommitted_unconsumed";
    reason: "authorization";
}> | Readonly<{
    kind: "refused";
    attemptRef: Readonly<{
        operation: "submit";
        attemptId: string;
    }>;
    submissionRef: Readonly<{
        epoch: Readonly<{
            version: "actql-submission-epoch/0.1";
            authorityScopeCid: string;
            epochNonce: string;
            notBefore: number;
            expiresAt: number;
            authenticator: string;
        }>;
        nonce: string;
    }>;
    intentCid: string;
    guarantee: "attempt_uncommitted_unconsumed";
    reason: "admission_capacity" | "epoch_expired" | "epoch_not_yet_valid" | "model_provider_selection_unavailable";
}> | Readonly<{
    kind: "conflict";
    attemptRef: Readonly<{
        operation: "submit";
        attemptId: string;
    }>;
    submissionRef: Readonly<{
        epoch: Readonly<{
            version: "actql-submission-epoch/0.1";
            authorityScopeCid: string;
            epochNonce: string;
            notBefore: number;
            expiresAt: number;
            authenticator: string;
        }>;
        nonce: string;
    }>;
    intentCid: string;
    reason: "intent" | "restart_decision" | "model_provider_selection";
}>;
export type WireSubmissionNameShape = string;
export type WireNamedSubmissionAttemptShape = Readonly<{
    kind: "observed";
    requestName: string;
    intentCid: string;
    attemptRef: Readonly<{
        operation: "submit";
        attemptId: string;
    }>;
    outcome: Readonly<{
        kind: "ready";
        submissionRef: Readonly<{
            epoch: Readonly<{
                version: "actql-submission-epoch/0.1";
                authorityScopeCid: string;
                epochNonce: string;
                notBefore: number;
                expiresAt: number;
                authenticator: string;
            }>;
            nonce: string;
        }>;
        intentCid: string;
        admission: Readonly<{
            ref: Readonly<{
                namespaceId: string;
                authorityScopeCid: string;
                runDefinitionCid: string;
            }>;
            durability: "volatile" | "durable";
            revision: number;
        }>;
        unresolvedHistory?: Readonly<{
            submissionRef: Readonly<{
                epoch: Readonly<{
                    version: "actql-submission-epoch/0.1";
                    authorityScopeCid: string;
                    epochNonce: string;
                    notBefore: number;
                    expiresAt: number;
                    authenticator: string;
                }>;
                nonce: string;
            }>;
            acknowledgement: "possible_prior_execution_and_effects";
        }>;
    }> | Readonly<{
        kind: "held";
        submissionRef: Readonly<{
            epoch: Readonly<{
                version: "actql-submission-epoch/0.1";
                authorityScopeCid: string;
                epochNonce: string;
                notBefore: number;
                expiresAt: number;
                authenticator: string;
            }>;
            nonce: string;
        }>;
        intentCid: string;
        held: Readonly<{
            kind: "held";
            requestId: string;
            prepareAttemptId: string;
            state: "waiting_checkpoint" | "resuming" | "ended";
            durability: "durable";
            lookupExpiresAt: string;
            checkpoint?: Readonly<{
                checkpointId: string;
                checkpointCid: string;
                kind: "run_scope" | "read_access" | "data_egress" | "cost_scope" | "effect_set";
                expiresAt: string;
            }>;
            endReason?: string;
            terminalErrorCode?: string;
        }>;
        unresolvedHistory?: Readonly<{
            submissionRef: Readonly<{
                epoch: Readonly<{
                    version: "actql-submission-epoch/0.1";
                    authorityScopeCid: string;
                    epochNonce: string;
                    notBefore: number;
                    expiresAt: number;
                    authenticator: string;
                }>;
                nonce: string;
            }>;
            acknowledgement: "possible_prior_execution_and_effects";
        }>;
    }> | Readonly<{
        kind: "preparing";
        submissionRef: Readonly<{
            epoch: Readonly<{
                version: "actql-submission-epoch/0.1";
                authorityScopeCid: string;
                epochNonce: string;
                notBefore: number;
                expiresAt: number;
                authenticator: string;
            }>;
            nonce: string;
        }>;
        intentCid: string;
        unresolvedHistory?: Readonly<{
            submissionRef: Readonly<{
                epoch: Readonly<{
                    version: "actql-submission-epoch/0.1";
                    authorityScopeCid: string;
                    epochNonce: string;
                    notBefore: number;
                    expiresAt: number;
                    authenticator: string;
                }>;
                nonce: string;
            }>;
            acknowledgement: "possible_prior_execution_and_effects";
        }>;
    }> | Readonly<{
        kind: "not_accepted";
        submissionRef: Readonly<{
            epoch: Readonly<{
                version: "actql-submission-epoch/0.1";
                authorityScopeCid: string;
                epochNonce: string;
                notBefore: number;
                expiresAt: number;
                authenticator: string;
            }>;
            nonce: string;
        }>;
        intentCid: string;
        checkObservation?: (WireCheckOutcomeShape) & (Readonly<{
            report?: Readonly<{
                scope?: Readonly<{
                    kind?: "bound_input";
                }>;
            }>;
            partial_report?: Readonly<{
                scope?: Readonly<{
                    kind?: "bound_input";
                }>;
            }>;
        }>);
        problem: Readonly<{
            code: string;
            classification: "invalid_input" | "requirements" | "implementation_limit" | "authorization" | "operation_failed";
        }>;
        unresolvedHistory?: Readonly<{
            submissionRef: Readonly<{
                epoch: Readonly<{
                    version: "actql-submission-epoch/0.1";
                    authorityScopeCid: string;
                    epochNonce: string;
                    notBefore: number;
                    expiresAt: number;
                    authenticator: string;
                }>;
                nonce: string;
            }>;
            acknowledgement: "possible_prior_execution_and_effects";
        }>;
    }> | Readonly<{
        kind: "preparation_failed";
        submissionRef: Readonly<{
            epoch: Readonly<{
                version: "actql-submission-epoch/0.1";
                authorityScopeCid: string;
                epochNonce: string;
                notBefore: number;
                expiresAt: number;
                authenticator: string;
            }>;
            nonce: string;
        }>;
        intentCid: string;
        checkObservation?: (WireCheckOutcomeShape) & (Readonly<{
            report?: Readonly<{
                scope?: Readonly<{
                    kind?: "bound_input";
                }>;
            }>;
            partial_report?: Readonly<{
                scope?: Readonly<{
                    kind?: "bound_input";
                }>;
            }>;
        }>);
        problem: Readonly<{
            code: string;
            classification: "invalid_input" | "requirements" | "implementation_limit" | "authorization" | "operation_failed";
        }>;
        unresolvedHistory?: Readonly<{
            submissionRef: Readonly<{
                epoch: Readonly<{
                    version: "actql-submission-epoch/0.1";
                    authorityScopeCid: string;
                    epochNonce: string;
                    notBefore: number;
                    expiresAt: number;
                    authenticator: string;
                }>;
                nonce: string;
            }>;
            acknowledgement: "possible_prior_execution_and_effects";
        }>;
    }> | Readonly<{
        kind: "unresolvable";
        submissionRef: Readonly<{
            epoch: Readonly<{
                version: "actql-submission-epoch/0.1";
                authorityScopeCid: string;
                epochNonce: string;
                notBefore: number;
                expiresAt: number;
                authenticator: string;
            }>;
            nonce: string;
        }>;
        problem: Readonly<{
            code: string;
        }>;
        unresolvedHistory?: Readonly<{
            submissionRef: Readonly<{
                epoch: Readonly<{
                    version: "actql-submission-epoch/0.1";
                    authorityScopeCid: string;
                    epochNonce: string;
                    notBefore: number;
                    expiresAt: number;
                    authenticator: string;
                }>;
                nonce: string;
            }>;
            acknowledgement: "possible_prior_execution_and_effects";
        }>;
    }>;
}> | Readonly<{
    kind: "refused";
    requestName: string;
    intentCid: string;
    attemptRef: Readonly<{
        operation: "submit";
        attemptId: string;
    }>;
    guarantee: "attempt_uncommitted_unconsumed";
    reason: "authorization" | "admission_capacity" | "epoch_expired" | "epoch_not_yet_valid";
}> | Readonly<{
    kind: "conflict";
    requestName: string;
    intentCid: string;
    attemptRef: Readonly<{
        operation: "submit";
        attemptId: string;
    }>;
    reason: "intent";
}>;
export type WireRunRefShape = Readonly<{
    namespaceId: string;
    authorityScopeCid: string;
    runDefinitionCid: string;
}>;
export type WireConnectionShape = Readonly<{
    mode: "local" | "remote" | "hybrid";
    owner: "local" | "remote" | "cloud";
    workspaceId?: string;
    consentRefs: readonly string[];
    runners: readonly string[];
    durability?: "volatile" | "durable";
    movementPolicyRef?: string;
    cloudConnectionRef?: string;
}>;
export type WireProfileShape = Readonly<{
    version: "actql-client-host/0.1";
    mode: "local" | "remote" | "hybrid";
    owner: "local" | "remote" | "cloud";
    durability: "volatile" | "durable";
    submissionEpoch?: Readonly<{
        version: "actql-submission-epoch/0.1";
        authorityScopeCid: string;
        epochNonce: string;
        notBefore: number;
        expiresAt: number;
        authenticator: string;
    }>;
    scopeRef: string;
    workspaceId?: string;
    capabilities: readonly string[];
    limits: Readonly<{
        maxReadWireBytes: number;
        maxRowWireBytes: number;
        maxRowRetainedValueBytes: number;
        maxRetainedValueBytes: number;
        maxRows: number;
        maxBatchRows: number;
        maxBatchRetainedValueBytes: number;
    }>;
}>;
export type WireAdmissionShape = Readonly<{
    ref: Readonly<{
        namespaceId: string;
        authorityScopeCid: string;
        runDefinitionCid: string;
    }>;
    durability: "volatile" | "durable";
    revision: number;
}>;
export type WireLookupFoundShape = Readonly<{
    kind: "found";
    requestId: string;
    ref: Readonly<{
        namespaceId: string;
        authorityScopeCid: string;
        runDefinitionCid: string;
    }>;
    durability: "volatile" | "durable";
    lookupExpiresAt: string;
}>;
export type WireLookupNotFoundShape = Readonly<{
    kind: "not_found";
}>;
export type WireLookupUnknownShape = Readonly<{
    kind: "unknown";
    reason: string;
}>;
export type WireHeldShape = Readonly<{
    kind: "held";
    requestId: string;
    prepareAttemptId: string;
    state: "waiting_checkpoint" | "resuming" | "ended";
    durability: "durable";
    lookupExpiresAt: string;
    checkpoint?: Readonly<{
        checkpointId: string;
        checkpointCid: string;
        kind: "run_scope" | "read_access" | "data_egress" | "cost_scope" | "effect_set";
        expiresAt: string;
    }>;
    endReason?: string;
    terminalErrorCode?: string;
}>;
export type WireCheckpointSummaryShape = Readonly<{
    checkpointId: string;
    checkpointCid: string;
    kind: "run_scope" | "read_access" | "data_egress" | "cost_scope" | "effect_set";
    phase: "preflight" | "commit";
    subject: Readonly<{
        kind: "prepare_attempt";
        prepareAttemptId: string;
        requestId: string;
    }> | Readonly<{
        kind: "run_unit";
        runId: string;
        runDefinitionCid: string;
    }>;
    requiredArtifact: Readonly<{
        type: string;
        cid: string;
    }>;
    reviewProjectionCid: string;
    requirements: readonly string[];
    createdAt: string;
    expiresAt: string;
    humanSummary: string;
}> | Readonly<{
    checkpointId: string;
    checkpointCid: string;
    kind: "model_invocation";
    phase: "preflight";
    subject: Readonly<{
        kind: "run_unit";
        runId: string;
        runDefinitionCid: string;
    }>;
    requiredArtifact: Readonly<{
        type: "model_invocation_scope";
        cid: string;
    }>;
    reviewProjectionCid: string;
    requirements: readonly "invocation_scope_approved"[];
    createdAt: string;
    expiresAt: string;
    humanSummary: string;
    preparedInvocationCid: string;
}>;
export type WireCheckpointReviewShape = Readonly<{
    kind: "review";
    checkpointCid: string;
    artifactCid: string;
    byteLength: number;
    contentBase64: string;
}>;
export type WireResolveItemShape = Readonly<{
    checkpointCid: string;
    resolutionWire: string;
    approvalEvidenceWire: string;
}>;
export type WireResolveResultShape = Readonly<{
    checkpointCid: string;
    status: "committed" | "duplicate" | "conflicting" | "expired" | "cancelled" | "invalid";
    decision?: "approved" | "rejected";
    resolutionCid?: string;
    reason?: string;
}>;
export type WireSubmitPreparationErrorShape = Readonly<{
    code: "ClientProgramInvalidInput" | "ClientParametersInvalid" | "ClientParametersTooLarge" | "ClientProgramUnsupported" | "ClientProgramAnalysisLimit" | "ClientProgramImplementationLimit" | "ClientProgramNeedsInputs" | "ClientProgramRejected";
}>;
export type WireCancellationShape = Readonly<{
    ref: Readonly<{
        namespaceId: string;
        authorityScopeCid: string;
        runDefinitionCid: string;
    }>;
    kind: "accepted" | "already_requested" | "already_terminal";
    revision: number;
    cancelRef: Readonly<{
        namespaceId: string;
        authorityScopeCid: string;
        runDefinitionCid: string;
        cancelId: string;
        expectedRevision: number;
    }>;
}>;
export type WireCancellationRefShape = Readonly<{
    namespaceId: string;
    authorityScopeCid: string;
    runDefinitionCid: string;
    cancelId: string;
    expectedRevision: number;
}>;
export type WireCancellationLookupShape = Readonly<{
    kind: "found";
    cancellation: Readonly<{
        ref: Readonly<{
            namespaceId: string;
            authorityScopeCid: string;
            runDefinitionCid: string;
        }>;
        kind: "accepted" | "already_requested" | "already_terminal";
        revision: number;
        cancelRef: Readonly<{
            namespaceId: string;
            authorityScopeCid: string;
            runDefinitionCid: string;
            cancelId: string;
            expectedRevision: number;
        }>;
    }>;
}> | Readonly<{
    kind: "unknown";
    cancelRef: Readonly<{
        namespaceId: string;
        authorityScopeCid: string;
        runDefinitionCid: string;
        cancelId: string;
        expectedRevision: number;
    }>;
}>;
export type WireOperationAttemptRefShape = Readonly<{
    operation: "submit" | "cancel";
    attemptId: string;
}>;
export type WireCancellationAttemptShape = Readonly<{
    kind: "accepted";
    attemptRef: Readonly<{
        operation: "cancel";
        attemptId: string;
    }>;
    cancellation: Readonly<{
        ref: Readonly<{
            namespaceId: string;
            authorityScopeCid: string;
            runDefinitionCid: string;
        }>;
        kind: "accepted";
        revision: number;
        cancelRef: Readonly<{
            namespaceId: string;
            authorityScopeCid: string;
            runDefinitionCid: string;
            cancelId: string;
            expectedRevision: number;
        }>;
    }>;
}> | Readonly<{
    kind: "already_satisfied";
    attemptRef: Readonly<{
        operation: "cancel";
        attemptId: string;
    }>;
    cancellation: Readonly<{
        ref: Readonly<{
            namespaceId: string;
            authorityScopeCid: string;
            runDefinitionCid: string;
        }>;
        kind: "already_requested" | "already_terminal";
        revision: number;
        cancelRef: Readonly<{
            namespaceId: string;
            authorityScopeCid: string;
            runDefinitionCid: string;
            cancelId: string;
            expectedRevision: number;
        }>;
    }>;
}> | Readonly<{
    kind: "refused";
    attemptRef: Readonly<{
        operation: "cancel";
        attemptId: string;
    }>;
    guarantee: "attempt_uncommitted_unconsumed";
    reason: "authorization" | "admission_capacity";
    cancelRef?: Readonly<{
        namespaceId: string;
        authorityScopeCid: string;
        runDefinitionCid: string;
        cancelId: string;
        expectedRevision: number;
    }>;
}> | Readonly<{
    kind: "conflict";
    attemptRef: Readonly<{
        operation: "cancel";
        attemptId: string;
    }>;
    reason: "intent" | "control_revision";
    cancelRef: Readonly<{
        namespaceId: string;
        authorityScopeCid: string;
        runDefinitionCid: string;
        cancelId: string;
        expectedRevision: number;
    }>;
}>;
export type WireRequestCancellationShape = Readonly<{
    requestId: string;
    kind: "accepted" | "already_requested" | "already_terminal";
    ref?: Readonly<{
        namespaceId: string;
        authorityScopeCid: string;
        runDefinitionCid: string;
    }>;
    revision?: number;
}>;
export type WireResourceListingShape = Readonly<{
    resourceConnection: string;
    observationCid: string;
    resources: readonly Readonly<{
        name: string;
        outcome: string;
    }>[];
    snapshotComplete: boolean;
    snapshotTruncated: boolean;
    resultTruncated: boolean;
}>;
export type WireResourceInspectionShape = Readonly<{
    resourceConnection: string;
    resource: string;
    observationCid: string;
    status: "ready" | "catalog_required";
    reason?: "listing_truncated" | "not_visible" | "not_observed" | "not_found" | "describe_unavailable";
    summaryJson?: string;
}>;
export type WireResourcePeekShape = Readonly<{
    resourceConnection: string;
    resource: string;
    observationCid: string;
    fields: readonly string[];
    rowsJson: string;
    limited: boolean;
}>;
export type WireResultDescriptionShape = Readonly<{
    ref: Readonly<{
        namespaceId: string;
        authorityScopeCid: string;
        runDefinitionCid: string;
    }>;
    resultName: string;
    programDefinitionCid: string;
    resultDefinitionCid: string;
    resultArtifactCid: string;
    resultSchemaCid: string;
    columns: readonly Readonly<{
        name: string;
        contract: WireValueContractShape;
    }>[];
    serialization: Readonly<{
        format: "json" | "jsonl" | "csv";
        version: "actql-json/0.1" | "actql-jsonl/0.1" | "actql-csv/0.1";
        contractCid: string;
    }>;
}>;
export type WireOwnerRefShape = Readonly<{
    kind: "run" | "effect" | "publication" | "delivery" | "site";
    scopeCid: string;
    streamCid: string;
}>;
export type WireOwnerCursorShape = Readonly<{
    owner: Readonly<{
        kind: "run" | "effect" | "publication" | "delivery" | "site";
        scopeCid: string;
        streamCid: string;
    }>;
    value: string;
}>;
export type WireOwnerObservationsShape = Readonly<{
    ref: Readonly<{
        namespaceId: string;
        authorityScopeCid: string;
        runDefinitionCid: string;
    }>;
    consistency: "non_atomic";
    ordering: "owner_local";
    owners: readonly (Readonly<{
        owner: "run" | "effect" | "publication" | "delivery" | "site";
        kind: "unavailable";
        problem?: Readonly<{
            kind: "acquisition_failed" | "limit_exceeded" | "history_unrecoverable" | "cursor_mismatch";
        }>;
    }> | Readonly<{
        owner: "run";
        ownerRef: Readonly<{
            kind: "run" | "effect" | "publication" | "delivery" | "site";
            scopeCid: string;
            streamCid: string;
        }>;
        kind: "observed";
        history: Readonly<{
            kind: "not_provided";
        }> | Readonly<{
            kind: "retention_expired";
        }> | Readonly<{
            kind: "history_unrecoverable";
        }> | Readonly<{
            kind: "cursor_mismatch";
        }> | Readonly<{
            kind: "cursor_expired";
        }> | Readonly<{
            kind: "limit_exceeded";
        }> | Readonly<{
            kind: "acquisition_failed";
        }> | Readonly<{
            kind: "page";
            entries: readonly Readonly<{
                revision: number;
                entryCid: string;
                state: "prepared" | "dispatching" | "applied" | "accepted" | "failed" | "unknown";
            }>[];
            cursor?: Readonly<{
                owner: Readonly<{
                    kind: "run" | "effect" | "publication" | "delivery" | "site";
                    scopeCid: string;
                    streamCid: string;
                }>;
                value: string;
            }>;
        }>;
        snapshot: Readonly<{
            revision?: number;
            value: WireRunStateShape;
        }>;
    }> | Readonly<{
        owner: "run";
        ownerRef: Readonly<{
            kind: "run" | "effect" | "publication" | "delivery" | "site";
            scopeCid: string;
            streamCid: string;
        }>;
        kind: "observed";
        history: Readonly<{
            kind: "not_provided";
        }> | Readonly<{
            kind: "retention_expired";
        }> | Readonly<{
            kind: "history_unrecoverable";
        }> | Readonly<{
            kind: "cursor_mismatch";
        }> | Readonly<{
            kind: "cursor_expired";
        }> | Readonly<{
            kind: "limit_exceeded";
        }> | Readonly<{
            kind: "acquisition_failed";
        }> | Readonly<{
            kind: "page";
            entries: readonly Readonly<{
                revision: number;
                entryCid: string;
                state: "prepared" | "dispatching" | "applied" | "accepted" | "failed" | "unknown";
            }>[];
            cursor?: Readonly<{
                owner: Readonly<{
                    kind: "run" | "effect" | "publication" | "delivery" | "site";
                    scopeCid: string;
                    streamCid: string;
                }>;
                value: string;
            }>;
        }>;
        snapshotProblem: Readonly<{
            kind: "limit_exceeded" | "acquisition_failed";
        }>;
    }> | Readonly<{
        owner: "effect";
        ownerRef: Readonly<{
            kind: "run" | "effect" | "publication" | "delivery" | "site";
            scopeCid: string;
            streamCid: string;
        }>;
        kind: "observed";
        history: Readonly<{
            kind: "not_provided";
        }> | Readonly<{
            kind: "retention_expired";
        }> | Readonly<{
            kind: "history_unrecoverable";
        }> | Readonly<{
            kind: "cursor_mismatch";
        }> | Readonly<{
            kind: "cursor_expired";
        }> | Readonly<{
            kind: "limit_exceeded";
        }> | Readonly<{
            kind: "acquisition_failed";
        }> | Readonly<{
            kind: "page";
            entries: readonly Readonly<{
                revision: number;
                entryCid: string;
                state: "prepared" | "dispatching" | "applied" | "accepted" | "failed" | "unknown";
            }>[];
            cursor?: Readonly<{
                owner: Readonly<{
                    kind: "run" | "effect" | "publication" | "delivery" | "site";
                    scopeCid: string;
                    streamCid: string;
                }>;
                value: string;
            }>;
        }>;
        snapshot: Readonly<{
            revision?: number;
            value: Readonly<{
                state: "prepared" | "dispatching" | "applied" | "accepted" | "failed" | "unknown";
            }>;
        }>;
    }> | Readonly<{
        owner: "effect";
        ownerRef: Readonly<{
            kind: "run" | "effect" | "publication" | "delivery" | "site";
            scopeCid: string;
            streamCid: string;
        }>;
        kind: "observed";
        history: Readonly<{
            kind: "not_provided";
        }> | Readonly<{
            kind: "retention_expired";
        }> | Readonly<{
            kind: "history_unrecoverable";
        }> | Readonly<{
            kind: "cursor_mismatch";
        }> | Readonly<{
            kind: "cursor_expired";
        }> | Readonly<{
            kind: "limit_exceeded";
        }> | Readonly<{
            kind: "acquisition_failed";
        }> | Readonly<{
            kind: "page";
            entries: readonly Readonly<{
                revision: number;
                entryCid: string;
                state: "prepared" | "dispatching" | "applied" | "accepted" | "failed" | "unknown";
            }>[];
            cursor?: Readonly<{
                owner: Readonly<{
                    kind: "run" | "effect" | "publication" | "delivery" | "site";
                    scopeCid: string;
                    streamCid: string;
                }>;
                value: string;
            }>;
        }>;
        snapshotProblem: Readonly<{
            kind: "limit_exceeded" | "acquisition_failed";
        }>;
    }>)[];
    revisionVector: readonly Readonly<{
        owner: Readonly<{
            kind: "run" | "effect" | "publication" | "delivery" | "site";
            scopeCid: string;
            streamCid: string;
        }>;
        snapshotCid?: string;
        historyHead?: null | Readonly<{
            generation: string;
            revision: number;
            entryCid: string;
        }>;
    }>[];
    unmatchedCursors?: readonly Readonly<{
        index: number;
        kind: "unavailable";
    }>[];
}>;
export type WireRunStateShape = Readonly<{
    version: "actql-run-state/0.1";
    run_id: string;
    status: "preparing" | "running" | "waiting_checkpoint" | "resuming" | "needs_reconciliation" | "succeeded" | "failed" | "cancelled";
    updated_at: string;
    checkpoint?: Readonly<{
        checkpoint_id: string;
        checkpoint_cid: string;
        kind: "run_scope" | "read_access" | "data_egress" | "cost_scope" | "effect_set" | "model_invocation";
    }>;
    next_action: Readonly<{
        kind: "resolve_checkpoint";
        checkpoint_id: string;
    }> | Readonly<{
        kind: "reconcile";
        effects: readonly string[];
    }> | Readonly<{
        kind: "read_result";
        results: readonly string[];
    }> | Readonly<{
        kind: "refresh_availability";
        results: readonly string[];
    }> | Readonly<{
        kind: "none";
    }> | Readonly<{
        kind: "reconcile_run";
        reason: "execution_unknown";
    }>;
    result_available: boolean;
    terminal_error?: Readonly<{
        code: string;
        message: string;
    }>;
    result_availability: Readonly<Record<string, Readonly<{
        state: "available" | "unavailable" | "unknown";
        observed_at: string;
        reason: "confirmed_present" | "retention_expired" | "deleted" | "policy_unavailable" | "integrity_failed" | "not_published" | "store_query_failed" | "clock_uncertain" | "verification_pending";
        cause_cid?: string;
    }>>>;
    control?: Readonly<{
        revision: number;
        cancellation_requested: boolean;
        physical_stop: "unknown" | "confirmed";
    }>;
    revision: number;
}>;
export type WireCheckOutcomeShape = Readonly<{
    outcome: "completed";
    report: Readonly<{
        runnable: Readonly<{
            verdict: "yes" | "no";
            reasons: readonly Readonly<{
                code: string;
            }>[];
        }>;
        context_ref: string;
        omissions?: Readonly<{
            requirements: true;
        }>;
        inputs: readonly Readonly<{
            document_id: "source" | "program" | "parameter_declarations" | "parameters";
            revision: string;
            kind: "text" | "structured";
            byte_length: number;
        }>[];
        coverage: Readonly<{
            limits: readonly (Readonly<{
                code: string;
            }> | Readonly<{
                code: "implementation_limit" | "analysis_budget_exhausted";
                location: Readonly<{
                    kind: "structured";
                    document_id: "program";
                    revision: string;
                    pointer: string;
                }>;
            }> | Readonly<{
                code: "implementation_limit";
                facts: Readonly<{
                    issue: "function_lowering_unresolved";
                }>;
                location?: Readonly<{
                    kind: "text";
                    document_id: "source";
                    revision: string;
                    start_byte: number;
                    end_byte: number;
                    precision: "exact" | "approximate";
                }>;
            }>)[];
            unresolved: readonly Readonly<{
                boundary: string;
                reason: "unresolved_protected";
            }>[];
        }>;
        reasons: readonly Readonly<{
            code: string;
            location?: Readonly<{
                kind: "text";
                document_id: "source";
                revision: string;
                start_byte: number;
                end_byte: number;
                precision: "exact" | "approximate";
            }> | Readonly<{
                kind: "structured";
                document_id: "program" | "parameter_declarations" | "parameters";
                revision: string;
                pointer: string;
            }>;
            fixes?: readonly Readonly<{
                code: "close_block_comment";
                applicability: "requires_review";
                risk: "syntax_structure";
                target: Readonly<{
                    document_id: "source";
                    revision: string;
                }>;
                edits: readonly Readonly<{
                    start_byte: number;
                    end_byte: number;
                    replacement: "*/";
                }>[];
            }>[];
            facts?: Readonly<{
                parameter: string;
            }> | Readonly<{
                parameter: string;
                expected_type: "null" | "boolean" | "number" | "string" | "array" | "object" | "date" | "timestamp" | "decimal" | "json" | "vector" | "resource_ref" | "content_ref" | "int64";
                actual_type: "null" | "boolean" | "number" | "string" | "array" | "object" | "date" | "timestamp" | "decimal" | "json" | "vector" | "resource_ref" | "content_ref" | "int64";
            }> | Readonly<{
                parameter: string;
                expected_type: "null" | "boolean" | "number" | "string" | "array" | "object" | "date" | "timestamp" | "decimal" | "json" | "vector" | "resource_ref" | "content_ref" | "int64";
                admission?: Readonly<{
                    contract_schema_cid: "sha256:0d5ed4927156362554b6ac4fe442158f28063afad953c27755c0f5b5e4c3c7c1";
                    kind: "parameter_declaration";
                    contract: WireValueContractShape;
                    supplier: "caller";
                    constraints: readonly (Readonly<{
                        kind: "numeric";
                        path: readonly (Readonly<{
                            kind: "field";
                            name: string;
                        }> | Readonly<{
                            kind: "items";
                        }>)[];
                        integer: boolean;
                        minimum?: number;
                        maximum?: number;
                    }> | Readonly<{
                        kind: "duration";
                        path: readonly (Readonly<{
                            kind: "field";
                            name: string;
                        }> | Readonly<{
                            kind: "items";
                        }>)[];
                    }> | Readonly<{
                        kind: "array_length";
                        path: readonly (Readonly<{
                            kind: "field";
                            name: string;
                        }> | Readonly<{
                            kind: "items";
                        }>)[];
                        length: number;
                    }>)[];
                }>;
            }> | Readonly<{
                parameter: string;
                constraint: "numeric" | "duration" | "array_length" | "array_size";
            }> | Readonly<{
                expected_type: "number" | "boolean" | "string";
            }> | Readonly<{
                parameter: string;
                domain: "positive_safe_integer" | "nonnegative_safe_integer" | "unit_fraction" | "finite_number" | "duration" | "positive_milliseconds" | "signed_milliseconds" | "timestamp";
            }> | Readonly<{
                operation: "components";
                issue: "invalid_kind" | "invalid_output_rows";
            }> | Readonly<{
                operation: "subgraph";
                issue: "invalid_node_selector";
            }> | Readonly<{
                document: "parameters" | "parameter_declarations";
                issue: "invalid_unicode" | "unexpected_end" | "unexpected_token" | "invalid_string" | "invalid_escape" | "invalid_number" | "number_out_of_range" | "negative_zero" | "expected_colon" | "expected_array_separator" | "expected_object_separator" | "duplicate_key" | "trailing_content";
            }> | Readonly<{
                issue: "unexpected_end" | "unexpected_token" | "invalid_escape" | "invalid_scalar" | "empty_identifier" | "unterminated_comment" | "invalid_number" | "invalid_parameter" | "unknown_reference" | "invalid_arguments" | "expected_boolean" | "invalid_bounds" | "function_lowering_unresolved" | "missing_field" | "wrong_type" | "unexpected_null" | "invalid_structure" | "avg_int64_unsupported" | "int64_to_number_unsupported" | "int64_to_decimal_unsupported";
            }> | Readonly<{
                contract_cid: "sha256:06bf3a01df4ba3997bb8379ff9e07a2be0d340b75f888533a826456e4c91c395";
                schema_cid: "sha256:1fcb08219e801ee9a2e78296e8e048669de86b0e479ce54069b944f9ebbf5de6";
                schema_pointer: "/schema";
                supplier: "checking_context_owner";
                stage: "checking";
            }> | Readonly<{
                profile_cid: "sha256:d771391b2e4f3e52a3cf48810571a09c6c272df64fbb77c245dfabcf456be5df";
                supplier: "checking_context_owner";
                stage: "checking";
            }> | Readonly<{
                namespace: string;
                connector: string;
                resource: string;
                view?: string;
            }> | Readonly<{
                namespace: string;
                reference: readonly Readonly<{
                    value: string;
                    quoted: boolean;
                }>[];
            }> | Readonly<{
                argument: "count" | "offset";
                constraint: "safe_integer";
                expected_type: "number" | "int64";
                maximum: 9007199254740991;
                minimum: 0 | 1;
                operation: "take";
                parameter: string;
                stage: "binding";
            }> | Readonly<{
                domain: "key_comparable_operands" | "matching_numeric_domains";
            }> | Readonly<{
                expected_carrier: "relation" | "vectors";
                actual_carrier: "relation" | "graph" | "events" | "vectors";
            }> | Readonly<{
                issue: "selection_missing" | "artifact_missing";
                supplier: "checking_context_owner";
                stage: "checking";
            }>;
        }>[];
        requirements: readonly Readonly<{
            code: "parameter_value_required" | "parameter_consumer_condition" | "host_capacity_policy_required" | "numeric_reduction_profile_required" | "calendar_profile_required";
            location?: Readonly<{
                kind: "text";
                document_id: "source";
                revision: string;
                start_byte: number;
                end_byte: number;
                precision: "exact" | "approximate";
            }> | Readonly<{
                kind: "structured";
                document_id: "program" | "parameter_declarations" | "parameters";
                revision: string;
                pointer: string;
            }>;
            fixes?: readonly Readonly<{
                code: "close_block_comment";
                applicability: "requires_review";
                risk: "syntax_structure";
                target: Readonly<{
                    document_id: "source";
                    revision: string;
                }>;
                edits: readonly Readonly<{
                    start_byte: number;
                    end_byte: number;
                    replacement: "*/";
                }>[];
            }>[];
            facts: Readonly<{
                parameter: string;
            }> | Readonly<{
                parameter: string;
                expected_type: "null" | "boolean" | "number" | "string" | "array" | "object" | "date" | "timestamp" | "decimal" | "json" | "vector" | "resource_ref" | "content_ref" | "int64";
                actual_type: "null" | "boolean" | "number" | "string" | "array" | "object" | "date" | "timestamp" | "decimal" | "json" | "vector" | "resource_ref" | "content_ref" | "int64";
            }> | Readonly<{
                parameter: string;
                expected_type: "null" | "boolean" | "number" | "string" | "array" | "object" | "date" | "timestamp" | "decimal" | "json" | "vector" | "resource_ref" | "content_ref" | "int64";
                admission?: Readonly<{
                    contract_schema_cid: "sha256:0d5ed4927156362554b6ac4fe442158f28063afad953c27755c0f5b5e4c3c7c1";
                    kind: "parameter_declaration";
                    contract: WireValueContractShape;
                    supplier: "caller";
                    constraints: readonly (Readonly<{
                        kind: "numeric";
                        path: readonly (Readonly<{
                            kind: "field";
                            name: string;
                        }> | Readonly<{
                            kind: "items";
                        }>)[];
                        integer: boolean;
                        minimum?: number;
                        maximum?: number;
                    }> | Readonly<{
                        kind: "duration";
                        path: readonly (Readonly<{
                            kind: "field";
                            name: string;
                        }> | Readonly<{
                            kind: "items";
                        }>)[];
                    }> | Readonly<{
                        kind: "array_length";
                        path: readonly (Readonly<{
                            kind: "field";
                            name: string;
                        }> | Readonly<{
                            kind: "items";
                        }>)[];
                        length: number;
                    }>)[];
                }>;
            }> | Readonly<{
                parameter: string;
                constraint: "numeric" | "duration" | "array_length" | "array_size";
            }> | Readonly<{
                expected_type: "number" | "boolean" | "string";
            }> | Readonly<{
                parameter: string;
                domain: "positive_safe_integer" | "nonnegative_safe_integer" | "unit_fraction" | "finite_number" | "duration" | "positive_milliseconds" | "signed_milliseconds" | "timestamp";
            }> | Readonly<{
                operation: "components";
                issue: "invalid_kind" | "invalid_output_rows";
            }> | Readonly<{
                operation: "subgraph";
                issue: "invalid_node_selector";
            }> | Readonly<{
                document: "parameters" | "parameter_declarations";
                issue: "invalid_unicode" | "unexpected_end" | "unexpected_token" | "invalid_string" | "invalid_escape" | "invalid_number" | "number_out_of_range" | "negative_zero" | "expected_colon" | "expected_array_separator" | "expected_object_separator" | "duplicate_key" | "trailing_content";
            }> | Readonly<{
                issue: "unexpected_end" | "unexpected_token" | "invalid_escape" | "invalid_scalar" | "empty_identifier" | "unterminated_comment" | "invalid_number" | "invalid_parameter" | "unknown_reference" | "invalid_arguments" | "expected_boolean" | "invalid_bounds" | "function_lowering_unresolved" | "missing_field" | "wrong_type" | "unexpected_null" | "invalid_structure" | "avg_int64_unsupported" | "int64_to_number_unsupported" | "int64_to_decimal_unsupported";
            }> | Readonly<{
                contract_cid: "sha256:06bf3a01df4ba3997bb8379ff9e07a2be0d340b75f888533a826456e4c91c395";
                schema_cid: "sha256:1fcb08219e801ee9a2e78296e8e048669de86b0e479ce54069b944f9ebbf5de6";
                schema_pointer: "/schema";
                supplier: "checking_context_owner";
                stage: "checking";
            }> | Readonly<{
                profile_cid: "sha256:d771391b2e4f3e52a3cf48810571a09c6c272df64fbb77c245dfabcf456be5df";
                supplier: "checking_context_owner";
                stage: "checking";
            }> | Readonly<{
                namespace: string;
                connector: string;
                resource: string;
                view?: string;
            }> | Readonly<{
                namespace: string;
                reference: readonly Readonly<{
                    value: string;
                    quoted: boolean;
                }>[];
            }> | Readonly<{
                argument: "count" | "offset";
                constraint: "safe_integer";
                expected_type: "number" | "int64";
                maximum: 9007199254740991;
                minimum: 0 | 1;
                operation: "take";
                parameter: string;
                stage: "binding";
            }> | Readonly<{
                domain: "key_comparable_operands" | "matching_numeric_domains";
            }> | Readonly<{
                expected_carrier: "relation" | "vectors";
                actual_carrier: "relation" | "graph" | "events" | "vectors";
            }> | Readonly<{
                issue: "selection_missing" | "artifact_missing";
                supplier: "checking_context_owner";
                stage: "checking";
            }>;
        }>[];
        scope: Readonly<{
            kind: "template_only" | "bound_input";
        }>;
        verdict: "invalid" | "undetermined" | "verified";
    }>;
    outcome_schema_cid: string;
    reason_schema_cid: "sha256:9dcec51989b05b2bee26426b1fdb1764a48318eed93c30a0860c45d8e7f2c50d";
    version: "actql-check-outcome/0.1";
}> | Readonly<{
    outcome: "failed";
    partial_report?: Readonly<{
        runnable: Readonly<{
            verdict: "yes" | "no";
            reasons: readonly Readonly<{
                code: string;
            }>[];
        }>;
        context_ref: string;
        omissions?: Readonly<{
            requirements: true;
        }>;
        inputs: readonly Readonly<{
            document_id: "source" | "program" | "parameter_declarations" | "parameters";
            revision: string;
            kind: "text" | "structured";
            byte_length: number;
        }>[];
        coverage: Readonly<{
            limits: readonly (Readonly<{
                code: string;
            }> | Readonly<{
                code: "implementation_limit" | "analysis_budget_exhausted";
                location: Readonly<{
                    kind: "structured";
                    document_id: "program";
                    revision: string;
                    pointer: string;
                }>;
            }> | Readonly<{
                code: "implementation_limit";
                facts: Readonly<{
                    issue: "function_lowering_unresolved";
                }>;
                location?: Readonly<{
                    kind: "text";
                    document_id: "source";
                    revision: string;
                    start_byte: number;
                    end_byte: number;
                    precision: "exact" | "approximate";
                }>;
            }>)[];
            unresolved: readonly Readonly<{
                boundary: string;
                reason: "unresolved_protected";
            }>[];
        }>;
        reasons: readonly Readonly<{
            code: string;
            location?: Readonly<{
                kind: "text";
                document_id: "source";
                revision: string;
                start_byte: number;
                end_byte: number;
                precision: "exact" | "approximate";
            }> | Readonly<{
                kind: "structured";
                document_id: "program" | "parameter_declarations" | "parameters";
                revision: string;
                pointer: string;
            }>;
            fixes?: readonly Readonly<{
                code: "close_block_comment";
                applicability: "requires_review";
                risk: "syntax_structure";
                target: Readonly<{
                    document_id: "source";
                    revision: string;
                }>;
                edits: readonly Readonly<{
                    start_byte: number;
                    end_byte: number;
                    replacement: "*/";
                }>[];
            }>[];
            facts?: Readonly<{
                parameter: string;
            }> | Readonly<{
                parameter: string;
                expected_type: "null" | "boolean" | "number" | "string" | "array" | "object" | "date" | "timestamp" | "decimal" | "json" | "vector" | "resource_ref" | "content_ref" | "int64";
                actual_type: "null" | "boolean" | "number" | "string" | "array" | "object" | "date" | "timestamp" | "decimal" | "json" | "vector" | "resource_ref" | "content_ref" | "int64";
            }> | Readonly<{
                parameter: string;
                expected_type: "null" | "boolean" | "number" | "string" | "array" | "object" | "date" | "timestamp" | "decimal" | "json" | "vector" | "resource_ref" | "content_ref" | "int64";
                admission?: Readonly<{
                    contract_schema_cid: "sha256:0d5ed4927156362554b6ac4fe442158f28063afad953c27755c0f5b5e4c3c7c1";
                    kind: "parameter_declaration";
                    contract: WireValueContractShape;
                    supplier: "caller";
                    constraints: readonly (Readonly<{
                        kind: "numeric";
                        path: readonly (Readonly<{
                            kind: "field";
                            name: string;
                        }> | Readonly<{
                            kind: "items";
                        }>)[];
                        integer: boolean;
                        minimum?: number;
                        maximum?: number;
                    }> | Readonly<{
                        kind: "duration";
                        path: readonly (Readonly<{
                            kind: "field";
                            name: string;
                        }> | Readonly<{
                            kind: "items";
                        }>)[];
                    }> | Readonly<{
                        kind: "array_length";
                        path: readonly (Readonly<{
                            kind: "field";
                            name: string;
                        }> | Readonly<{
                            kind: "items";
                        }>)[];
                        length: number;
                    }>)[];
                }>;
            }> | Readonly<{
                parameter: string;
                constraint: "numeric" | "duration" | "array_length" | "array_size";
            }> | Readonly<{
                expected_type: "number" | "boolean" | "string";
            }> | Readonly<{
                parameter: string;
                domain: "positive_safe_integer" | "nonnegative_safe_integer" | "unit_fraction" | "finite_number" | "duration" | "positive_milliseconds" | "signed_milliseconds" | "timestamp";
            }> | Readonly<{
                operation: "components";
                issue: "invalid_kind" | "invalid_output_rows";
            }> | Readonly<{
                operation: "subgraph";
                issue: "invalid_node_selector";
            }> | Readonly<{
                document: "parameters" | "parameter_declarations";
                issue: "invalid_unicode" | "unexpected_end" | "unexpected_token" | "invalid_string" | "invalid_escape" | "invalid_number" | "number_out_of_range" | "negative_zero" | "expected_colon" | "expected_array_separator" | "expected_object_separator" | "duplicate_key" | "trailing_content";
            }> | Readonly<{
                issue: "unexpected_end" | "unexpected_token" | "invalid_escape" | "invalid_scalar" | "empty_identifier" | "unterminated_comment" | "invalid_number" | "invalid_parameter" | "unknown_reference" | "invalid_arguments" | "expected_boolean" | "invalid_bounds" | "function_lowering_unresolved" | "missing_field" | "wrong_type" | "unexpected_null" | "invalid_structure" | "avg_int64_unsupported" | "int64_to_number_unsupported" | "int64_to_decimal_unsupported";
            }> | Readonly<{
                contract_cid: "sha256:06bf3a01df4ba3997bb8379ff9e07a2be0d340b75f888533a826456e4c91c395";
                schema_cid: "sha256:1fcb08219e801ee9a2e78296e8e048669de86b0e479ce54069b944f9ebbf5de6";
                schema_pointer: "/schema";
                supplier: "checking_context_owner";
                stage: "checking";
            }> | Readonly<{
                profile_cid: "sha256:d771391b2e4f3e52a3cf48810571a09c6c272df64fbb77c245dfabcf456be5df";
                supplier: "checking_context_owner";
                stage: "checking";
            }> | Readonly<{
                namespace: string;
                connector: string;
                resource: string;
                view?: string;
            }> | Readonly<{
                namespace: string;
                reference: readonly Readonly<{
                    value: string;
                    quoted: boolean;
                }>[];
            }> | Readonly<{
                argument: "count" | "offset";
                constraint: "safe_integer";
                expected_type: "number" | "int64";
                maximum: 9007199254740991;
                minimum: 0 | 1;
                operation: "take";
                parameter: string;
                stage: "binding";
            }> | Readonly<{
                domain: "key_comparable_operands" | "matching_numeric_domains";
            }> | Readonly<{
                expected_carrier: "relation" | "vectors";
                actual_carrier: "relation" | "graph" | "events" | "vectors";
            }> | Readonly<{
                issue: "selection_missing" | "artifact_missing";
                supplier: "checking_context_owner";
                stage: "checking";
            }>;
        }>[];
        requirements: readonly Readonly<{
            code: "parameter_value_required" | "parameter_consumer_condition" | "host_capacity_policy_required" | "numeric_reduction_profile_required" | "calendar_profile_required";
            location?: Readonly<{
                kind: "text";
                document_id: "source";
                revision: string;
                start_byte: number;
                end_byte: number;
                precision: "exact" | "approximate";
            }> | Readonly<{
                kind: "structured";
                document_id: "program" | "parameter_declarations" | "parameters";
                revision: string;
                pointer: string;
            }>;
            fixes?: readonly Readonly<{
                code: "close_block_comment";
                applicability: "requires_review";
                risk: "syntax_structure";
                target: Readonly<{
                    document_id: "source";
                    revision: string;
                }>;
                edits: readonly Readonly<{
                    start_byte: number;
                    end_byte: number;
                    replacement: "*/";
                }>[];
            }>[];
            facts: Readonly<{
                parameter: string;
            }> | Readonly<{
                parameter: string;
                expected_type: "null" | "boolean" | "number" | "string" | "array" | "object" | "date" | "timestamp" | "decimal" | "json" | "vector" | "resource_ref" | "content_ref" | "int64";
                actual_type: "null" | "boolean" | "number" | "string" | "array" | "object" | "date" | "timestamp" | "decimal" | "json" | "vector" | "resource_ref" | "content_ref" | "int64";
            }> | Readonly<{
                parameter: string;
                expected_type: "null" | "boolean" | "number" | "string" | "array" | "object" | "date" | "timestamp" | "decimal" | "json" | "vector" | "resource_ref" | "content_ref" | "int64";
                admission?: Readonly<{
                    contract_schema_cid: "sha256:0d5ed4927156362554b6ac4fe442158f28063afad953c27755c0f5b5e4c3c7c1";
                    kind: "parameter_declaration";
                    contract: WireValueContractShape;
                    supplier: "caller";
                    constraints: readonly (Readonly<{
                        kind: "numeric";
                        path: readonly (Readonly<{
                            kind: "field";
                            name: string;
                        }> | Readonly<{
                            kind: "items";
                        }>)[];
                        integer: boolean;
                        minimum?: number;
                        maximum?: number;
                    }> | Readonly<{
                        kind: "duration";
                        path: readonly (Readonly<{
                            kind: "field";
                            name: string;
                        }> | Readonly<{
                            kind: "items";
                        }>)[];
                    }> | Readonly<{
                        kind: "array_length";
                        path: readonly (Readonly<{
                            kind: "field";
                            name: string;
                        }> | Readonly<{
                            kind: "items";
                        }>)[];
                        length: number;
                    }>)[];
                }>;
            }> | Readonly<{
                parameter: string;
                constraint: "numeric" | "duration" | "array_length" | "array_size";
            }> | Readonly<{
                expected_type: "number" | "boolean" | "string";
            }> | Readonly<{
                parameter: string;
                domain: "positive_safe_integer" | "nonnegative_safe_integer" | "unit_fraction" | "finite_number" | "duration" | "positive_milliseconds" | "signed_milliseconds" | "timestamp";
            }> | Readonly<{
                operation: "components";
                issue: "invalid_kind" | "invalid_output_rows";
            }> | Readonly<{
                operation: "subgraph";
                issue: "invalid_node_selector";
            }> | Readonly<{
                document: "parameters" | "parameter_declarations";
                issue: "invalid_unicode" | "unexpected_end" | "unexpected_token" | "invalid_string" | "invalid_escape" | "invalid_number" | "number_out_of_range" | "negative_zero" | "expected_colon" | "expected_array_separator" | "expected_object_separator" | "duplicate_key" | "trailing_content";
            }> | Readonly<{
                issue: "unexpected_end" | "unexpected_token" | "invalid_escape" | "invalid_scalar" | "empty_identifier" | "unterminated_comment" | "invalid_number" | "invalid_parameter" | "unknown_reference" | "invalid_arguments" | "expected_boolean" | "invalid_bounds" | "function_lowering_unresolved" | "missing_field" | "wrong_type" | "unexpected_null" | "invalid_structure" | "avg_int64_unsupported" | "int64_to_number_unsupported" | "int64_to_decimal_unsupported";
            }> | Readonly<{
                contract_cid: "sha256:06bf3a01df4ba3997bb8379ff9e07a2be0d340b75f888533a826456e4c91c395";
                schema_cid: "sha256:1fcb08219e801ee9a2e78296e8e048669de86b0e479ce54069b944f9ebbf5de6";
                schema_pointer: "/schema";
                supplier: "checking_context_owner";
                stage: "checking";
            }> | Readonly<{
                profile_cid: "sha256:d771391b2e4f3e52a3cf48810571a09c6c272df64fbb77c245dfabcf456be5df";
                supplier: "checking_context_owner";
                stage: "checking";
            }> | Readonly<{
                namespace: string;
                connector: string;
                resource: string;
                view?: string;
            }> | Readonly<{
                namespace: string;
                reference: readonly Readonly<{
                    value: string;
                    quoted: boolean;
                }>[];
            }> | Readonly<{
                argument: "count" | "offset";
                constraint: "safe_integer";
                expected_type: "number" | "int64";
                maximum: 9007199254740991;
                minimum: 0 | 1;
                operation: "take";
                parameter: string;
                stage: "binding";
            }> | Readonly<{
                domain: "key_comparable_operands" | "matching_numeric_domains";
            }> | Readonly<{
                expected_carrier: "relation" | "vectors";
                actual_carrier: "relation" | "graph" | "events" | "vectors";
            }> | Readonly<{
                issue: "selection_missing" | "artifact_missing";
                supplier: "checking_context_owner";
                stage: "checking";
            }>;
        }>[];
        scope: Readonly<{
            kind: "template_only" | "bound_input";
        }>;
        verdict: "invalid" | "undetermined";
    }>;
    problem: Readonly<{
        code: string;
    }>;
    correlation_ref: string;
    outcome_schema_cid: string;
    reason_schema_cid: "sha256:9dcec51989b05b2bee26426b1fdb1764a48318eed93c30a0860c45d8e7f2c50d";
    version: "actql-check-outcome/0.1";
}> | Readonly<{
    correlation_ref: string;
    outcome: "unavailable";
    problem: Readonly<{
        code: string;
    }>;
    outcome_schema_cid: string;
    reason_schema_cid: "sha256:9dcec51989b05b2bee26426b1fdb1764a48318eed93c30a0860c45d8e7f2c50d";
    version: "actql-check-outcome/0.1";
}>;
export type WireCheckLocationShape = Readonly<{
    kind: "text";
    document_id: "source";
    revision: string;
    start_byte: number;
    end_byte: number;
    precision: "exact" | "approximate";
}> | Readonly<{
    kind: "structured";
    document_id: "program" | "parameter_declarations" | "parameters";
    revision: string;
    pointer: string;
}>;
export type WireCheckFixShape = Readonly<{
    code: "close_block_comment";
    applicability: "requires_review";
    risk: "syntax_structure";
    target: Readonly<{
        document_id: "source";
        revision: string;
    }>;
    edits: readonly Readonly<{
        start_byte: number;
        end_byte: number;
        replacement: "*/";
    }>[];
}>;
export declare const clientHostOperations: readonly ClientHostOperation[];
export declare function clientHostRequestKeys(operation: unknown, body?: unknown): string[] | undefined;
export declare function validClientRequestOptionalFields(operation: unknown, body: unknown): boolean;
export declare function validSubmissionEpochShape(value: unknown): value is WireSubmissionEpochShape;
export declare function validSubmissionRefShape(value: unknown): value is WireSubmissionRefShape;
export declare function validSubmissionOutcomeShape(value: unknown): value is WireSubmissionOutcomeShape;
export declare function validSubmissionLookupShape(value: unknown): value is WireSubmissionLookupShape;
export declare function validSubmissionRestartShape(value: unknown): value is WireSubmissionRestartShape;
export declare function validSubmissionAttemptShape(value: unknown): value is WireSubmissionAttemptShape;
export declare function validSubmissionNameShape(value: unknown): value is WireSubmissionNameShape;
export declare function validNamedSubmissionAttemptShape(value: unknown): value is WireNamedSubmissionAttemptShape;
export declare function validRunRefShape(value: unknown): value is WireRunRefShape;
export declare function validConnectionShape(value: unknown): value is WireConnectionShape;
export declare function validProfileShape(value: unknown): value is WireProfileShape;
export declare function validAdmissionShape(value: unknown): value is WireAdmissionShape;
export declare function validLookupFoundShape(value: unknown): value is WireLookupFoundShape;
export declare function validLookupNotFoundShape(value: unknown): value is WireLookupNotFoundShape;
export declare function validLookupUnknownShape(value: unknown): value is WireLookupUnknownShape;
export declare function validHeldShape(value: unknown): value is WireHeldShape;
export declare function validCheckpointSummaryShape(value: unknown): value is WireCheckpointSummaryShape;
export declare function validCheckpointReviewShape(value: unknown): value is WireCheckpointReviewShape;
export declare function validResolveItemShape(value: unknown): value is WireResolveItemShape;
export declare function validResolveResultShape(value: unknown): value is WireResolveResultShape;
export declare function validSubmitPreparationErrorShape(value: unknown): value is WireSubmitPreparationErrorShape;
export declare function validCancellationShape(value: unknown): value is WireCancellationShape;
export declare function validCancellationRefShape(value: unknown): value is WireCancellationRefShape;
export declare function validCancellationLookupShape(value: unknown): value is WireCancellationLookupShape;
export declare function validOperationAttemptRefShape(value: unknown): value is WireOperationAttemptRefShape;
export declare function validCancellationAttemptShape(value: unknown): value is WireCancellationAttemptShape;
export declare function validRequestCancellationShape(value: unknown): value is WireRequestCancellationShape;
export declare function validResourceListingShape(value: unknown): value is WireResourceListingShape;
export declare function validResourceInspectionShape(value: unknown): value is WireResourceInspectionShape;
export declare function validResourcePeekShape(value: unknown): value is WireResourcePeekShape;
export declare function validResultDescriptionShape(value: unknown): value is WireResultDescriptionShape;
export declare function validOwnerRefShape(value: unknown): value is WireOwnerRefShape;
export declare function validOwnerCursorShape(value: unknown): value is WireOwnerCursorShape;
export declare function validOwnerObservationsShape(value: unknown): value is WireOwnerObservationsShape;
export declare function validCheckOutcomeShape(value: unknown): value is WireCheckOutcomeShape;
export declare function validProfileContract(value: unknown, selected: WireConnectionShape): value is WireProfileShape;
export declare function validAdmissionContract(value: unknown, selected: WireConnectionShape): value is WireAdmissionShape;
export declare function validHeldContract(value: unknown, expected: string): value is WireHeldShape;
export declare function validRequestLookupContract(value: unknown, expected: string): value is WireLookupFoundShape | WireLookupNotFoundShape | WireLookupUnknownShape | WireHeldShape;
export declare function validCheckOutcomeContract(value: unknown): value is WireCheckOutcomeShape;

// Linked MoonBit wire policy.
import type {WireRunView, WireControlCommand, WireControlOperationRef} from './interactive-control.generated.js';
import type {WireAttachedRun, WireConnection, WireOwnerCursor, WireOwnerObservations, WireOwnerRef, WireRunRef} from './index.js';
export declare function originalHttpDeadline(now: number, expiresAt: number, operationTimeout: number, keyed: boolean): Readonly<{remaining: number; keyed: boolean}>;
export declare function clientErrorHttpStatus(code: string): number;
export declare function clientPublicHttpError(code: string): Readonly<{status: number; code: string}>;
export declare function validWaitWireFields(until: unknown, since: unknown): boolean;
export declare function credentialHttpRequestHeaderLimit(): number;
export declare function ownCredentialResponseHeaderNames(names: unknown,
  validate: ((names: readonly string[]) => boolean) | undefined, reject: () => never): readonly string[];
export declare function waitAfterHttpReadFollowUp(configuredMs: number,
  wait: (durationMs: number) => Promise<void>): Promise<void> | null;
export declare function waitAfterHttpReadResponse(status: number, configuredMs: number,
  wait: (durationMs: number) => Promise<void>): Promise<void> | null;
export declare function admitAttachReference(ref: unknown, check: (ref: unknown) => boolean): WireRunRef | undefined;
export declare function admitAttachedRun(value: unknown, selected: WireConnection, requested: WireRunRef,
  check: (value: unknown, selected: WireConnection) => boolean): WireAttachedRun;
export declare function validInspectHostInput(validRef: boolean, validLimits: () => boolean): boolean;
export declare function readBoundedInspectWire(wire: unknown, maxBytes: number,
  measure: (text: string) => number, parse: (text: string) => unknown): unknown;
export declare function sameControlOperationRef(left: WireControlOperationRef, right: WireControlOperationRef): boolean;
export declare function clientHttpViewIssue(operation: string, body: unknown, expected: WireRunRef | undefined,
  view: unknown, shapes: Readonly<{
    plan(value: unknown): boolean;
    inspect(value: unknown): boolean;
    explanation(value: unknown): boolean;
    context(value: unknown): boolean;
    staticExplanation(value: unknown): boolean;
    sample(value: unknown): boolean;
    control(value: unknown, original: WireControlOperationRef): boolean;
    withinLimits(value: unknown, limits: Readonly<{maxWireBytes: number; maxNodes: number; maxDepth: number}>): boolean;
    resumeRef(command: WireControlCommand): WireControlOperationRef;
  }>, encodedBytes: () => number): string | undefined;
export declare function validRunInspectView(view: unknown, expected: WireRunRef | undefined,
  shape: (view: unknown) => boolean): view is WireRunView;
export declare function validInspectLegacyState(view: WireRunView): boolean;
export declare function inspectHasPark<T>(pause: T | undefined): pause is T;
export declare function validOwnerWireRequest(body: unknown, cursorShape: (value: unknown) => boolean): boolean;
export declare function ownerWireLimits(): Readonly<{maxEntries:number;maxWireBytes:number}>;
export declare function validOwnerWireReply(value: unknown, ref: WireRunRef,
  limits: {maxEntries:number;maxWireBytes:number;cursors?:readonly WireOwnerCursor[]},
  refShape: (value:unknown) => boolean, measure: (value:unknown, maxBytes:number) => boolean,
  shape: (value:unknown) => boolean): value is WireOwnerObservations;
export declare function ownerSnapshotChecks(value: WireOwnerObservations, ref: WireRunRef):
  readonly {expected:string; claim:unknown}[];
export declare function ownerSnapshotMatches(computed: string, expected: string): boolean;
export declare function defaultOwnerWireRequest(cursors?: readonly WireOwnerCursor[], maxEntries?: number, maxWireBytes?: number):
  {cursors:readonly WireOwnerCursor[];maxEntries:number;maxWireBytes:number};
type Position = {generation:string;revision:number;entryCid:string};
type Observed = Extract<WireOwnerObservations['owners'][number], {kind:'observed'}>;
export declare function ownerHostKey(value: unknown, admit: (value:unknown) => string): string;
export declare function validOwnerPosition(value: unknown, admit: (value:unknown) => boolean): value is Position;
export declare function validOwnerHostCursors(cursors: unknown, ownerKey: (value:unknown) => string): boolean;
export declare function prepareOwnerSources<T>(supplied: readonly T[], codecAvailable:boolean,
  capture: (source:T, isProblem:boolean) => T, ownerKey: (value:unknown) => string,
  validate: (kinds:readonly string[],keys:readonly string[],problems:readonly string[]) => boolean): readonly T[] | undefined;
export declare function projectOwnerSnapshot<T>(value: T, limit: number,
  validate: (fields:readonly string[],revision:()=>number,limit:number,measure:()=>number) => '' | 'acquisition_failed' | 'limit_exceeded',
  measure: () => number, capture: () => T): {snapshot?:T; snapshotProblem?: {kind:'limit_exceeded'|'acquisition_failed'}};
export declare function planOwnerHistory(formal: boolean, index: number, decode: () => unknown):
  {history:Observed['history'];read:boolean;after:Position|null};
export declare function projectOwnerHistory(page: unknown, owner: WireOwnerRef,
  problem: (kind:string) => boolean, project: () => unknown, sign: (position:Position) => string):
  {history:Observed['history'];head:Position|null|undefined};
export declare function ownerDisclosure<T>(collected: readonly unknown[], cursorKeys:readonly string[],
  ownerKey:(value:unknown) => string,
  select:(kinds:readonly WireOwnerRef['kind'][],dispositions:readonly number[],keys:readonly string[],cursors:readonly string[]) => T): T;
export declare function projectObservedOwner(owner: WireOwnerRef, snapshot: unknown, problem: unknown,
  history: Observed['history'], head: Position | null | undefined, digest: () => string):
  {view:Observed;vector:{owner:WireOwnerRef;snapshotCid?:string;historyHead?:Position|null}};
export declare function setUnmatchedOwnerCursors(envelope: unknown, indices: readonly number[]): void;
export declare function fitOwnerProjection(view: unknown, vector: unknown, slotBytes: number,
  fit: (slotBytes:number, history:boolean, snapshot:boolean, measure:(step:'full'|'drop_history'|'drop_snapshot')=>number)=>boolean,
  measure:()=>number, appendView:()=>void, appendVector:()=>void): boolean;
export declare function validOwnerCursorClock(value: unknown): value is number;
export declare function ownerCursorExpiry(now: number, maxAge: number): number;
export declare function ownerCursorTime(expiry: number, now: () => number): 'cursor_mismatch' | 'cursor_expired' | 'matched';
export declare function acceptedCredentialHttpStatus(accepted: boolean,
  status: () => number | undefined, requestedRange: boolean): boolean;
export declare function credentialTokenFits(token: string, maximum: number): boolean;
export declare function modelHttpCredentialEnvironmentValid(name: string): boolean;
export declare function modelHttpChatAcceptsCompletion(installation: unknown): boolean;
export declare function registeredSdkRequestHeaderCountValid(count: number): boolean;
export declare function modelHttpRequestLimitsFit(bodyBytes: number, headerBytes: number, headerCount: number): boolean;
export declare function registeredSdkRequestMatches(provider: string, options: unknown, route: unknown,
  providerOptions: unknown, compareWire: (expected: unknown) => boolean,
  sameValue: (left: unknown, right: unknown) => boolean): boolean;
export declare function registeredSdkFactoryRouteMatches(provider: string, modelId: string, route: unknown): boolean;
export declare function modelHttpRequestBoundedTotal(limit: number, previous: number, incoming: number): number;
export declare function registeredSdkCredentialWirePositionValid(header: string, prefix: string,
  placeholder: string, maximum: number): boolean;
export declare function registeredSdkCredentialHeaderPosition(selected: number, position: number, header: string,
  marker: string, name: string, value: string): number;
export declare function registeredSdkCredentialReplacement(token: string, tokenMaximum: number, marker: string,
  prefix: string, headerBytes: number, headerMaximum: number): string | undefined;
export declare function validCredentialGrantCid(cid: string): boolean;
export declare function effectHttpReadLimits(): Readonly<{
  response_read_quantum: number; max_reads: number;
}>;
export declare function effectHttpOriginal(origin: string, resourceOrigin: string, path: string, method: string,
  environment: string | undefined, siteKey: string, body: string, limit: number,
  headers: readonly (readonly [string, string])[], authenticationName?: string, authenticationPrefix?: string): Readonly<{
    credentialReference: string;
    prepareRequest<Physical>(url: string, secret: string, verb: string, names: readonly string[],
      values: readonly string[], body: string, expiresAt: number, now: () => number,
      preparePhysical: () => Physical, refuse: (code: string) => never): Readonly<{
      verb: 'GET' | 'POST' | 'PUT' | 'PATCH' | 'DELETE';
      remaining: number;
      physical: Physical;
      assertCurrent(beforeClock: () => void): void;
      authorize(maximum: () => number, borrowSecret: (reference: string, expiresAt: number) => unknown,
        beforeClock: () => void): Promise<readonly [string, string]>;
    }>;
  }> | undefined;
export declare function credentialHttpBearerPrefix(): string;
export declare function credentialHttpAuthorizationHeaders(
  presentation: string, secret: string): readonly (readonly [string, string])[];

export declare function httpsRequestBodyBudget(maximum: number): Readonly<{
  accept(bytes: number): boolean;
  received(): number;
  readCount(available: number, quantum: number): number;
}>;
export declare function httpsDeclaredBodyFits(value: string, maximum: number): boolean;
export declare function httpsExactRoute(method: string, path: string, expectedMethod: string, expectedPath: string): boolean;
export declare function httpsRoutePrefix(method: string, path: string, expectedMethod: string, prefix: string): boolean;
export declare function httpsExactRequestBody(announced: string, expected: string): Readonly<{
  accept(bytes: number): boolean;
  complete(): boolean;
}> | null;
export declare function installedHttpHostFields(names: readonly string[]): boolean;
export declare function installedHttpAuthorizationFields(names: readonly string[]): boolean;
export declare function defaultHttpRequestBytes(): number;
export declare function acceptsInstalledHttpRequest(directory: string, maximum: number): boolean;
export declare function httpsListenerPort(port: number): boolean;
export declare function httpsListenerProgress(): Readonly<{
  accepting(): boolean;
  stopAdmission(): boolean;
  draining(outstanding: number): boolean;
  listenerClosed(): boolean;
  recordListenerClosed(): void;
  finished(): boolean;
  finish(): void;
}>;
export declare function httpsResponseProgress(): Readonly<{
  mayReply(headersSent: boolean): boolean;
  start(status: number, headersSent: boolean, writeHead: () => void): boolean;
  write(bytes: number): boolean;
  end(): boolean;
}>;

export declare function nodeStartupStateRoot(
  hasOverride: boolean, supplied: string,
  resolvePath: (path: string) => string, resolveHome: (relative: string) => string,
): string | null;
export declare function nodeStartupFilePlatform(os: string, arch: string): 'darwin-arm64' | 'darwin-x64' | 'linux-x64-gnu' | null;
type ObservationLimit<T> = Readonly<{name: string; value: T}>;
type ObservationSelection = Readonly<{
  keys: readonly string[];
  requested: readonly string[] | undefined;
  removed: readonly string[] | undefined;
}>;
type ObservationInput = Readonly<{
  keys: readonly string[];
  scope: string | undefined;
  revision: string | undefined;
  limits: readonly ObservationLimit<number>[] | undefined;
  operations: ObservationSelection | undefined;
  correlationDisabled: boolean;
  correlations: ObservationSelection | undefined;
  measurements: ObservationSelection | undefined;
  attributes: ObservationSelection | undefined;
  events: Readonly<{keys: readonly string[]; level: string | undefined}> | undefined;
}>;
type ObservationLimits = readonly ObservationLimit<number>[];
type ObservationAdmission = Readonly<{$tag: 0; _0:
  'InvalidHostObservationConfiguration' | 'InvalidHostObservationSelection' |
  'InvalidHostObservationLimit' | 'UnsupportedObservationCostSource'}> |
  Readonly<{$tag: 1; _0: Readonly<{
    scope: string; revision: string; limits: ObservationLimits;
    operations: readonly string[]; correlations: readonly string[]; measurements: readonly string[];
    correlation: boolean; externalTrace: boolean; attributeExclusions: readonly string[];
    eventLevel: 'lifecycle' | 'diagnostic';
  }>}>;
type ObservationSettings = Extract<ObservationAdmission, {$tag: 1}>['_0'];
type ObservationNumber = Readonly<{$tag: 0} | {$tag: 1; _0: number}>;
type ObservationEvent = Readonly<{name: string; operation: string; event: string; primaryOnly: boolean}>;
type ObservationFacts = Readonly<{
  diagnostic: ObservationEvent | undefined;
  operation: string; event: string; outcome: string | undefined; checkVerdict: string | undefined;
  task: ObservationNumber; attempt: ObservationNumber; slot: ObservationNumber; revision: ObservationNumber;
  cleanupPending: boolean | -1; physicalStop: string | undefined;
  primaryDiagnostic: Readonly<{code: string; phase: string; kind: string;
    task: ObservationNumber; unit: ObservationNumber; step: ObservationNumber}> | undefined;
  definition: string | undefined; runId: string | undefined; attemptCid: string | undefined;
  ingress: boolean; httpMethod: string | undefined; statusCode: ObservationNumber; borrowed: readonly string[];
}>;
type ObservationAttribute = Readonly<{$tag: 0; _0: string; _1: string} |
  {$tag: 1; _0: string; _1: number} | {$tag: 2; _0: string; _1: boolean} | {$tag: 3; _0: string}>;
export declare function hostObservationProfile(ledgerAttributes: readonly string[]): Readonly<{
  limits: ObservationLimits;
  requiredAttributes: readonly string[];
  availableMeasurements: readonly ('duration' | 'resources' | 'rows')[];
  maxOperations: number; maxCorrelations: number; maxMeasurements: number; maxAttributes: number;
  version: 'actql-observation/0.1';
  validCid(value: string): boolean;
  validRunId(value: string): boolean;
  diagnostic(settings: ObservationSettings, name: string, phase: string | undefined):
    readonly ObservationEvent[];
  admitRecord(settings: ObservationSettings, operation: string, event: string,
    logical: readonly string[] | undefined, selectedRows: boolean):
    'skip' | 'emit' | 'limited' | 'rowsUnavailable' | 'requiredAttributeExcluded';
  localBudget(settings: ObservationSettings): Readonly<{
    nextSequence(): number;
    recordExtent(bytes: number): number;
    fitsRecord(bytes: number): boolean;
    canQueue(records: number, bytes: number, next: number): boolean;
    canRecordInSegment(records: number): boolean;
    canRetainOperation(children: number): boolean;
    canStartSegment(active: number): boolean;
  }>;
  project(settings: ObservationSettings, facts: ObservationFacts): readonly ObservationAttribute[];
  select(input: ObservationInput | undefined): ObservationAdmission;
}>;

type RequestLimits = Readonly<{
  formats: readonly ('json' | 'yaml' | 'aql-json' | 'aql-yaml' | 'aql' | 'aql-text' | 'sql')[];
  checkpoints: Readonly<{maxPageItems: number; maxCursorLength: number; maxReviewBytes: number; maxResolveItems: number}>;
  resources: Readonly<{maxQueryLength: number; maxListItems: number; maxInspectBytes: number;
    maxPeekFields: number; maxPeekRows: number; maxPeekBytes: number}>;
  description: Readonly<{maxWireBytes: number; maxNodes: number; maxDepth: number}>;
  checkpointCandidate: RequestLimits['description'];
}>;
type RequestShape = (value: unknown) => boolean;
type RequestShapes = Readonly<{
  keys(operation: string, body: unknown): readonly string[] | undefined;
  optional(operation: string, body: unknown): boolean;
  connection: RequestShape; run: RequestShape; submission: RequestShape;
  restart(value: unknown, fresh: unknown): boolean;
  submissionName: RequestShape; attempt: RequestShape; sample: RequestShape;
  control: RequestShape; command: RequestShape; resolve: RequestShape; cursor: RequestShape;
  cancellation: RequestShape;
}>;
export declare function clientRequestLimits(): RequestLimits;
export declare function clientWorkspaceAssertion(asserted: unknown, installed: unknown): boolean;
export declare function validClientSubmissionLabel(text: string, bytes: number): boolean;
export declare function admitClientRequest(limits: RequestLimits, shapes: RequestShapes, operation: string, body: unknown): boolean;

export declare function wireCancellationTarget(value: unknown, expected: unknown, validRef: (item: unknown) => boolean, validOutcome: (item: unknown) => boolean): boolean;

export declare function wireCancellationOutcome(value: unknown, expected: unknown, validRef: (item: unknown) => boolean, validOutcome: (item: unknown) => boolean): boolean;

export declare function wireCancellationLookup(value: unknown, expected: unknown, validRef: (item: unknown) => boolean, validOutcome: (item: unknown) => boolean): boolean;

export declare function wireCancellationAttempt(value: unknown, expected: unknown, attempt: unknown, validRef: (item: unknown) => boolean, validOutcome: (item: unknown) => boolean): boolean;

export declare function wireResultDescription(value: unknown, expected: unknown): boolean;

export declare function wireControlLookup(value: unknown, expected: unknown): boolean;

export declare function wireRequestCancellation(value: unknown, expected: unknown): boolean;

export declare function wireExplanationBinding(view: unknown): boolean;
export declare function wireExplanationPlanBinding(plan: unknown, facts: unknown): boolean;
export declare function validRunSampleReferenceView(view: unknown, expected: WireRunRef,
  shape: (value: unknown) => boolean): boolean;

export declare function wireCheckpointPage(value: unknown, limit: number, id: unknown, summary: (item: unknown) => boolean): boolean;

export declare function wireResolveResults(value: unknown, items: unknown, shape: (item: unknown) => boolean): boolean;

export declare function wireDeliveryLookup(value: unknown, expected: unknown, attempt: (item: unknown) => boolean, record: (item: unknown) => boolean, receipt: (item: unknown) => boolean): boolean;

export declare function wireResourceListing(value: unknown, expected: unknown): boolean;

export declare function wireResourceInspection(value: unknown, expected: unknown, size: (text: string) => number, parse: (text: string) => unknown): boolean;

export declare function wireResourcePeek(value: unknown, expected: unknown, size: (text: string) => number, parse: (text: string) => unknown): boolean;

export declare function wireEpochOrder(value: unknown): boolean;

export declare function wireSameSubmission(left: unknown, right: unknown): boolean;

export declare function wireSubmissionRestart(original: unknown, fresh: unknown): boolean;

type SubmissionShapes = Readonly<{
  request: RequestShapes;
  admission(value: unknown, selected: WireConnection): boolean;
  held(value: unknown, id: string): boolean;
  check: RequestShape;
  outcome: RequestShape;
  lookup: RequestShape;
}>;

export declare function wireSubmitReply(shapes: SubmissionShapes, value: unknown, selected: WireConnection, id: string): boolean;

export declare function wireSubmissionOutcome(shapes: SubmissionShapes, value: unknown, selected: WireConnection, expected: unknown, intent: unknown, history: unknown, provided: boolean): boolean;

export declare function wireSubmissionLookup(shapes: SubmissionShapes, value: unknown, selected: WireConnection, expected: unknown): boolean;

export declare function wireSubmissionAttempt(shapes: SubmissionShapes, value: unknown, selected: WireConnection, expected: unknown, intent: unknown, attempt: unknown, history: unknown): boolean;

export declare function wireNamedSubmissionAttempt(shapes: SubmissionShapes, value: unknown, selected: WireConnection, name: unknown, candidate: unknown, intent: unknown, attempt: unknown): boolean;
