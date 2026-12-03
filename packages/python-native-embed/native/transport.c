#include "transport.h"
#include "embed_posix.h"

#include <moonbit.h>
#include <sqlite3.h>
#include <stdatomic.h>
#include <string.h>

extern int32_t actql_embed_owner_loop(void);

enum { REQUEST_CAPACITY = 16, MAX_NAME = 256, MAX_BODY = 16 * 1024 * 1024,
       INPUT_BUDGET = 32 * 1024 * 1024 };
enum { NEW, RUNNING, CLOSING, CLOSED, CLEANUP_UNCONFIRMED };
enum { REPLY = 1, CHUNK = 2, OPERATION_ERROR = 3 };

struct EmbedRequest {
    int slot;
    unsigned refs;
    int completion[2];
    int sql_writer;
    int sql_code;
    int done;
    int abandoned;
    size_t name_length;
    size_t body_length;
    unsigned char *input;
    EmbedReply sql_reply;
    EmbedReply reply;
};

static struct {
    pthread_mutex_t lock;
    pthread_cond_t changed;
    pthread_cond_t sql_ready;
    pthread_t owner;
    pthread_t sql_worker;
    int phase;
    int owner_exited;
    int owner_status;
    int retirement_error;
    int sql_stopping;
    int ingress[2];
    size_t held_input;
    EmbedRequest *active[REQUEST_CAPACITY];
    size_t pending_head, pending_size;
    EmbedRequest *pending[REQUEST_CAPACITY];
    size_t sql_head, sql_size;
    EmbedRequest *sql[REQUEST_CAPACITY];
} state = {
    .lock = PTHREAD_MUTEX_INITIALIZER,
    .changed = PTHREAD_COND_INITIALIZER,
    .sql_ready = PTHREAD_COND_INITIALIZER,
};
static _Atomic pid_t process_id;

static void close_pair(const int pipe[2]) {
    close(pipe[0]);
    close(pipe[1]);
}

static int new_pipe(int pipe[2]) {
    if (moonbit_embed_new_pipe(pipe) < 0) return -1;
    for (int i = 0; i < 2; ++i) {
        if (fcntl(pipe[i], F_SETFL, O_NONBLOCK) < 0 || fcntl(pipe[i], F_SETFD, FD_CLOEXEC) < 0) {
            int error = errno;
            close_pair(pipe);
            errno = error;
            return -1;
        }
    }
    return 0;
}

static void notify(int writer) {
    const char byte = 1;
    ssize_t count;
    do {
        count = moonbit_embed_private_pipe_write(writer, &byte, 1);
    } while (count < 0 && errno == EINTR);
    // A full pipe already has a pending wakeup. A closed reader no longer
    // accepts notifications, and its writer is retired by its owner.
}

void embed_reply_release(EmbedReply *reply) {
    free(reply->data);
    *reply = (EmbedReply){0};
}

static EmbedReply copy_reply(int kind, const void *data, size_t length) {
    unsigned char *copy = length ? malloc(length) : NULL;
    if (length && !copy) return (EmbedReply){0};
    if (length) memcpy(copy, data, length);
    return (EmbedReply){kind, copy, length};
}

static void release_input_locked(EmbedRequest *request) {
    if (!request->input) return;
    free(request->input);
    request->input = NULL;
    state.held_input -= request->name_length + request->body_length;
}

static void release_request_locked(EmbedRequest *request) {
    if (--request->refs) return;
    close_pair(request->completion);
    free(request);
}

static void release_slot_locked(EmbedRequest *request) {
    state.active[request->slot - 1] = NULL;
    release_request_locked(request);
}

static void complete_locked(EmbedRequest *request, int kind, const void *data, size_t length) {
    request->done = 1;
    // The worker still owns the input if the operation ended before its notification.
    if (request->sql_writer < 0) release_input_locked(request);
    embed_reply_release(&request->sql_reply);
    if (request->abandoned) {
        release_slot_locked(request);
        return;
    }
    request->reply = copy_reply(kind, data, length);
    notify(request->completion[1]);
    close(request->completion[1]);
    request->completion[1] = -1;
}

static int execute_sqlite(sqlite3_stmt *query, const EmbedRequest *request, EmbedReply *reply) {
    if (!query) return SQLITE_ERROR;
    int code = sqlite3_bind_blob(query, 1, request->input + request->name_length,
                                 (int)request->body_length, SQLITE_STATIC);
    if (code == SQLITE_OK) {
        code = sqlite3_step(query);
        if (code == SQLITE_ROW) {
            *reply = copy_reply(CHUNK, sqlite3_column_blob(query, 0),
                                (size_t)sqlite3_column_bytes(query, 0));
            code = reply->kind ? SQLITE_OK : SQLITE_NOMEM;
        }
    }
    sqlite3_reset(query);
    sqlite3_clear_bindings(query);
    return code;
}

static void *run_sqlite(void *unused) {
    (void)unused;
    sqlite3 *database = NULL;
    sqlite3_stmt *query = NULL;
    if (sqlite3_open(":memory:", &database) == SQLITE_OK) {
        sqlite3_prepare_v2(database, "SELECT ?1", -1, &query, NULL);
    }
    pthread_mutex_lock(&state.lock);
    while (!state.sql_stopping || state.sql_size) {
        if (!state.sql_size) {
            pthread_cond_wait(&state.sql_ready, &state.lock);
            continue;
        }
        EmbedRequest *request = state.sql[state.sql_head];
        state.sql_head = (state.sql_head + 1) % REQUEST_CAPACITY;
        --state.sql_size;
        pthread_mutex_unlock(&state.lock);

        EmbedReply reply = {0};
        int code = execute_sqlite(query, request, &reply);

        pthread_mutex_lock(&state.lock);
        // execute_sqlite has cleared its SQLITE_STATIC input binding.
        release_input_locked(request);
        request->sql_code = code;
        if (request->done) {
            embed_reply_release(&reply);
        } else {
            request->sql_reply = reply;
        }
        notify(request->sql_writer);
        close(request->sql_writer);
        request->sql_writer = -1;
        release_request_locked(request);
    }
    pthread_mutex_unlock(&state.lock);
    sqlite3_finalize(query);
    sqlite3_close(database);
    return NULL;
}

static void runtime_signals(sigset_t *signals) {
    sigemptyset(signals);
    sigaddset(signals, SIGCHLD);
#ifdef __linux__
    sigaddset(signals, SIGUSR1);
#endif
}

int32_t actql_embed_block_runtime_signals(void) {
    sigset_t signals;
    runtime_signals(&signals);
    return pthread_sigmask(SIG_BLOCK, &signals, NULL) == 0;
}

static void retire_locked(int error) {
    if (error) {
        state.retirement_error = error;
        state.phase = CLEANUP_UNCONFIRMED;
    } else {
        close_pair(state.ingress);
        state.phase = CLOSED;
    }
    pthread_cond_broadcast(&state.changed);
}

static void *run_owner(void *unused) {
    (void)unused;
    moonbit_init();
    int status = actql_embed_owner_loop();

    pthread_mutex_lock(&state.lock);
    state.owner_exited = 1;
    state.owner_status = status;
    state.sql_stopping = 1;
    pthread_cond_signal(&state.sql_ready);
    pthread_mutex_unlock(&state.lock);
    int error = pthread_join(state.sql_worker, NULL);

    pthread_mutex_lock(&state.lock);
    if (!state.retirement_error) state.retirement_error = error;
    const char failure[] = "{\"code\":\"embedded_owner_stopped\"}";
    for (size_t i = 0; i < REQUEST_CAPACITY; ++i) {
        EmbedRequest *request = state.active[i];
        if (request && !request->done) {
            complete_locked(request, OPERATION_ERROR, failure, sizeof(failure) - 1);
        }
    }
    pthread_mutex_unlock(&state.lock);
    return NULL;
}

int embed_check_process(void) {
    pid_t pid = atomic_load(&process_id);
    if (!pid || pid == getpid()) return 0;
    errno = ECHILD;
    return -1;
}

int embed_start(void) {
    pid_t unset = 0;
    atomic_compare_exchange_strong(&process_id, &unset, getpid());
    if (embed_check_process() < 0) return -1;
    pthread_mutex_lock(&state.lock);
    if (state.phase != NEW) {
        pthread_mutex_unlock(&state.lock);
        errno = EALREADY;
        return -1;
    }
    if (new_pipe(state.ingress) < 0) {
        int error = errno;
        pthread_mutex_unlock(&state.lock);
        errno = error;
        return -1;
    }
    sigset_t signals;
    runtime_signals(&signals);
    int error = moonbit_embed_create_thread(pthread_create, &state.sql_worker, NULL,
                                           run_sqlite, NULL, &signals);
    if (error) {
        close_pair(state.ingress);
        pthread_mutex_unlock(&state.lock);
        errno = error;
        return -1;
    }
    error = moonbit_embed_create_thread(pthread_create, &state.owner, NULL, run_owner, NULL, &signals);
    if (error) {
        state.phase = CLOSING;
        state.sql_stopping = 1;
        pthread_cond_signal(&state.sql_ready);
        pthread_mutex_unlock(&state.lock);
        int join_error = pthread_join(state.sql_worker, NULL);
        pthread_mutex_lock(&state.lock);
        retire_locked(join_error);
        pthread_mutex_unlock(&state.lock);
        errno = join_error ? join_error : error;
        return -1;
    }
    state.phase = RUNNING;
    pthread_mutex_unlock(&state.lock);
    return 0;
}

int embed_close(void) {
    if (embed_check_process() < 0) return -1;
    pthread_mutex_lock(&state.lock);
    while (state.phase == CLOSING) pthread_cond_wait(&state.changed, &state.lock);
    if (state.phase != RUNNING) {
        int error = state.retirement_error;
        int status = state.owner_status;
        pthread_mutex_unlock(&state.lock);
        if (!error && !status) return 0;
        errno = error ? error : EIO;
        return -1;
    }
    state.phase = CLOSING;
    notify(state.ingress[1]);
    pthread_mutex_unlock(&state.lock);
    int error = pthread_join(state.owner, NULL);
    pthread_mutex_lock(&state.lock);
    if (!error) error = state.retirement_error;
    retire_locked(error);
    int status = state.owner_status;
    pthread_mutex_unlock(&state.lock);
    if (!error && !status) return 0;
    errno = error ? error : EIO;
    return -1;
}

EmbedRequest *embed_submit(const char *name, size_t name_length, const char *body, size_t body_length) {
    if (embed_check_process() < 0) return NULL;
    if (!name_length || name_length > MAX_NAME || body_length > MAX_BODY) {
        errno = EMSGSIZE;
        return NULL;
    }
    const size_t size = name_length + body_length;
    pthread_mutex_lock(&state.lock);
    int error = EBUSY;
    size_t slot = 0;
    while (slot < REQUEST_CAPACITY && state.active[slot]) ++slot;
    if (state.phase != RUNNING || state.owner_exited) {
        error = EPIPE;
    } else if (slot < REQUEST_CAPACITY && size <= INPUT_BUDGET - state.held_input) {
        EmbedRequest *request = calloc(1, sizeof(*request));
        if (request) {
            request->input = malloc(size);
            if (request->input && new_pipe(request->completion) == 0) {
                memcpy(request->input, name, name_length);
                memcpy(request->input + name_length, body, body_length);
                request->name_length = name_length;
                request->body_length = body_length;
                request->sql_writer = -1;
                request->slot = (int)slot + 1;
                request->refs = 2;
                state.active[slot] = request;
                state.held_input += size;
                state.pending[(state.pending_head + state.pending_size) % REQUEST_CAPACITY] = request;
                ++state.pending_size;
                notify(state.ingress[1]);
                pthread_mutex_unlock(&state.lock);
                return request;
            }
            error = request->input ? errno : ENOMEM;
            free(request->input);
            free(request);
        } else {
            error = ENOMEM;
        }
    }
    pthread_mutex_unlock(&state.lock);
    errno = error;
    return NULL;
}

int embed_request_fd(const EmbedRequest *request) {
    if (embed_check_process() < 0) return -1;
    return request->completion[0];
}

int embed_take(EmbedRequest *request, EmbedReply *reply) {
    if (embed_check_process() < 0) return -1;
    pthread_mutex_lock(&state.lock);
    if (!request->done || request->abandoned) {
        int error = request->abandoned ? EALREADY : EAGAIN;
        pthread_mutex_unlock(&state.lock);
        errno = error;
        return -1;
    }
    *reply = request->reply;
    request->reply = (EmbedReply){0};
    request->abandoned = 1;
    release_slot_locked(request);
    pthread_mutex_unlock(&state.lock);
    if (reply->kind) return 0;
    errno = ENOMEM;
    return -1;
}

void embed_request_release(EmbedRequest *request) {
    if (embed_check_process() < 0) return;
    pthread_mutex_lock(&state.lock);
    if (!request->abandoned) {
        request->abandoned = 1;
        if (request->done) {
            embed_reply_release(&request->reply);
            release_slot_locked(request);
        }
    }
    release_request_locked(request);
    pthread_mutex_unlock(&state.lock);
}

int32_t actql_embed_ingress(void) {
    // The MoonBit loop owns this end. The closer retains only the writer.
    const int fd = state.ingress[0];
    state.ingress[0] = -1;
    return fd;
}

int32_t actql_embed_next(void) {
    pthread_mutex_lock(&state.lock);
    int slot = state.phase == CLOSING ? -1 : 0;
    while (state.pending_size) {
        EmbedRequest *request = state.pending[state.pending_head];
        state.pending_head = (state.pending_head + 1) % REQUEST_CAPACITY;
        --state.pending_size;
        if (!request->abandoned) {
            slot = request->slot;
            break;
        }
        release_input_locked(request);
        release_slot_locked(request);
    }
    pthread_mutex_unlock(&state.lock);
    return slot;
}

moonbit_bytes_t actql_embed_name(int32_t slot) {
    const EmbedRequest *request = state.active[slot - 1];
    moonbit_bytes_t name = moonbit_make_bytes_raw((int)request->name_length);
    memcpy(name, request->input, request->name_length);
    return name;
}

int32_t actql_embed_sqlite_submit(int32_t slot) {
    int pipe[2];
    if (new_pipe(pipe) < 0) return -1;
    pthread_mutex_lock(&state.lock);
    EmbedRequest *request = state.active[slot - 1];
    request->sql_writer = pipe[1];
    ++request->refs;
    state.sql[(state.sql_head + state.sql_size) % REQUEST_CAPACITY] = request;
    ++state.sql_size;
    pthread_cond_signal(&state.sql_ready);
    pthread_mutex_unlock(&state.lock);
    return pipe[0];
}

int32_t actql_embed_fd_valid(int32_t fd) {
    return fd >= 0;
}

int32_t actql_embed_sqlite_code(int32_t slot) {
    pthread_mutex_lock(&state.lock);
    int code = state.active[slot - 1]->sql_code;
    pthread_mutex_unlock(&state.lock);
    return code;
}

moonbit_bytes_t actql_embed_sqlite_bytes(int32_t slot) {
    pthread_mutex_lock(&state.lock);
    EmbedReply *reply = &state.active[slot - 1]->sql_reply;
    moonbit_bytes_t body = moonbit_make_bytes_raw((int)reply->length);
    if (reply->length) memcpy(body, reply->data, reply->length);
    embed_reply_release(reply);
    pthread_mutex_unlock(&state.lock);
    return body;
}

void actql_embed_complete(int32_t slot, int32_t kind, moonbit_bytes_t bytes, int32_t length) {
    pthread_mutex_lock(&state.lock);
    complete_locked(state.active[slot - 1], kind, bytes, (size_t)length);
    pthread_mutex_unlock(&state.lock);
}
