"""Resolve compose service hostnames to 127.0.0.1 inside the single container.

The app expects hosts `postgres`, `redis` and `localstack` (docker-compose DNS names).
The entrypoint also appends these to /etc/hosts; this is a belt-and-braces fallback for
any process that resolves through the Python socket module.
"""
import socket

_HOSTS = {
    "postgres": "127.0.0.1",
    "redis": "127.0.0.1",
    "localstack": "127.0.0.1",
}

_orig_getaddrinfo = socket.getaddrinfo


def getaddrinfo(host, *args, **kwargs):
    try:
        if host in _HOSTS:
            host = _HOSTS[host]
    except TypeError:
        pass
    return _orig_getaddrinfo(host, *args, **kwargs)


socket.getaddrinfo = getaddrinfo

_orig_gethostbyname = socket.gethostbyname


def gethostbyname(host):
    if host in _HOSTS:
        host = _HOSTS[host]
    return _orig_gethostbyname(host)


socket.gethostbyname = gethostbyname

_orig_create_connection = socket.create_connection


def create_connection(address, *args, **kwargs):
    try:
        host, port = address
        if host in _HOSTS:
            address = (_HOSTS[host], port)
    except (TypeError, ValueError):
        pass
    return _orig_create_connection(address, *args, **kwargs)


socket.create_connection = create_connection
