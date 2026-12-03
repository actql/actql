#ifndef ACTQL_PYTHON_NATIVE_EMBED_TRANSPORT_H
#define ACTQL_PYTHON_NATIVE_EMBED_TRANSPORT_H

#include <stddef.h>

typedef struct EmbedRequest EmbedRequest;

typedef struct {
    int kind;
    unsigned char *data;
    size_t length;
} EmbedReply;

/* Each successful submit lends one request reference to the caller. The owner
   has its own reference until terminal publication, even if the caller leaves. */
int embed_start(void);
int embed_check_process(void);
int embed_close(void);
EmbedRequest *embed_submit(const char *name, size_t name_length,
                           const char *body, size_t body_length);
int embed_request_fd(const EmbedRequest *request);
int embed_take(EmbedRequest *request, EmbedReply *reply);
void embed_reply_release(EmbedReply *reply);
void embed_request_release(EmbedRequest *request);

#endif
