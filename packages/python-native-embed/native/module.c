#define PY_SSIZE_T_CLEAN
#include <Python.h>

#include "transport.h"

#include <errno.h>
#include <poll.h>

static const char request_capsule[] = "actql_native_embed.request";

static void release_request(PyObject *capsule) {
    EmbedRequest *request = PyCapsule_GetPointer(capsule, request_capsule);
    if (request) embed_request_release(request);
}

static PyObject *native_start(PyObject *self, PyObject *unused) {
    (void)self;
    (void)unused;
    if (embed_start() < 0) return PyErr_SetFromErrno(PyExc_OSError);
    Py_RETURN_NONE;
}

static PyObject *native_close(PyObject *self, PyObject *unused) {
    (void)self;
    (void)unused;
    int status, failure;
    Py_BEGIN_ALLOW_THREADS
    status = embed_close();
    failure = errno;
    Py_END_ALLOW_THREADS
    if (status < 0) {
        errno = failure;
        return PyErr_SetFromErrno(PyExc_OSError);
    }
    Py_RETURN_NONE;
}

static PyObject *native_submit(PyObject *self, PyObject *args) {
    (void)self;
    PyObject *operation;
    const char *body;
    Py_ssize_t name_length, body_length;
    if (!PyArg_ParseTuple(args, "Uy#:submit", &operation, &body, &body_length)) return NULL;
    const char *name = PyUnicode_AsUTF8AndSize(operation, &name_length);
    if (!name) return NULL;
    EmbedRequest *request = embed_submit(name, (size_t)name_length, body, (size_t)body_length);
    if (!request) return PyErr_SetFromErrno(PyExc_OSError);
    PyObject *capsule = PyCapsule_New(request, request_capsule, release_request);
    if (!capsule) embed_request_release(request);
    return capsule;
}

static PyObject *native_fileno(PyObject *self, PyObject *capsule) {
    (void)self;
    EmbedRequest *request = PyCapsule_GetPointer(capsule, request_capsule);
    if (!request) return NULL;
    int fd = embed_request_fd(request);
    return fd < 0 ? PyErr_SetFromErrno(PyExc_OSError) : PyLong_FromLong(fd);
}

static PyObject *native_wait(PyObject *self, PyObject *capsule) {
    (void)self;
    EmbedRequest *request = PyCapsule_GetPointer(capsule, request_capsule);
    if (!request) return NULL;
    const int fd = embed_request_fd(request);
    if (fd < 0) return PyErr_SetFromErrno(PyExc_OSError);
    struct pollfd reader = {.fd = fd, .events = POLLIN};
    for (;;) {
        int count, failure;
        Py_BEGIN_ALLOW_THREADS
        count = poll(&reader, 1, 100);
        failure = errno;
        Py_END_ALLOW_THREADS
        if (PyErr_CheckSignals() < 0) return NULL;
        if (count > 0) Py_RETURN_NONE;
        if (count < 0 && failure != EINTR) {
            errno = failure;
            return PyErr_SetFromErrno(PyExc_OSError);
        }
    }
}

static PyObject *native_take(PyObject *self, PyObject *capsule) {
    (void)self;
    EmbedRequest *request = PyCapsule_GetPointer(capsule, request_capsule);
    if (!request) return NULL;
    EmbedReply reply = {0};
    if (embed_take(request, &reply) < 0) return PyErr_SetFromErrno(PyExc_OSError);
    const char *data = reply.length ? (const char *)reply.data : "";
    PyObject *value = Py_BuildValue("(iy#)", reply.kind, data, (Py_ssize_t)reply.length);
    embed_reply_release(&reply);
    return value;
}

static void shutdown_owner(void) {
    (void)embed_close();
}

static PyMethodDef methods[] = {
    {"start", native_start, METH_NOARGS, NULL},
    {"close", native_close, METH_NOARGS, NULL},
    {"submit", native_submit, METH_VARARGS, NULL},
    {"fileno", native_fileno, METH_O, NULL},
    {"wait", native_wait, METH_O, NULL},
    {"take", native_take, METH_O, NULL},
    {NULL, NULL, 0, NULL},
};

static struct PyModuleDef definition = {
    .m_base = PyModuleDef_HEAD_INIT,
    .m_name = "_native",
    .m_size = -1,
    .m_methods = methods,
};

PyMODINIT_FUNC PyInit__native(void) {
    if (PyInterpreterState_Get() != PyInterpreterState_Main()) {
        return PyErr_Format(PyExc_ImportError, "Native embedding requires the main Python interpreter");
    }
    PyObject *module = PyModule_Create(&definition);
    if (!module) return NULL;
    if (Py_AtExit(shutdown_owner) < 0) {
        Py_DECREF(module);
        return PyErr_Format(PyExc_ImportError, "Could not register the native shutdown hook");
    }
    return module;
}
