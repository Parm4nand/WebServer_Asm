# Minimal HTTP/1.0 Server in x86-64 Assembly

A tiny HTTP server written in x86-64 assembly using raw Linux syscalls — no libc, no external dependencies. It handles `GET` and `POST` requests, forks a child process per connection so multiple clients are served concurrently, and returns `HTTP/1.0 200 OK` on success.

## Features

- **GET** — opens the requested path read-only and streams its contents back to the client after a `200 OK` status line.
- **POST** — opens the requested path for writing (`O_WRONLY | O_CREAT`, mode `0777`) and writes the request body to it, then returns `200 OK`.
- **Concurrency** — `fork(2)` per connection. The parent immediately closes its copy of the client socket and loops back to `accept`; each child handles one request and exits.
- **No libc** — every operation is a direct syscall (`socket`, `bind`, `listen`, `accept`, `fork`, `read`, `write`, `open`, `close`, `wait4`, `exit`). The binary is statically linked and tiny.

## Requirements

- **x86-64 Linux** (uses the x86-64 syscall ABI — `syscall` instruction, argument registers `rdi`, `rsi`, `rdx`, `r10`, `r8`, `r9`).
- **GNU Assembler (`as`) and GNU `ld`** — from the `binutils` package. Source is GAS syntax with `.intel_syntax noprefix`, so no NASM needed.
- **Root privileges** — the server binds to port **80**, which requires `CAP_NET_BIND_SERVICE`. Run with `sudo`.

## Build

The `compile` script wraps the assembler and linker:

```sh
as --64 main.s -o main.o
ld main.o -o main
```

To build:

```sh
chmod +x compile
./compile
```

This produces an executable named `main` in the current directory. If your source file is not named `main.s`, edit `compile` accordingly (or rename the file).

## Run

```sh
sudo ./main
```

The server binds to `0.0.0.0:80` and blocks in `accept`, waiting for connections. It runs until you interrupt it (`Ctrl+C`).

> **Note on paths.** The request path is used verbatim, including the leading `/`. `GET /tmp/foo` reads `/tmp/foo`; `GET /index.html` attempts to open `/index.html` at the filesystem root, not in your current directory. Use absolute paths, or `cd /` before running, or point requests at files under `/tmp`.

## Testing

### GET

```sh
echo "hello from the server" > /tmp/test.txt
curl http://localhost/tmp/test.txt
# hello from the server
```

### POST

```sh
curl -X POST --data-binary "hello world" http://localhost/tmp/upload.txt
cat /tmp/upload.txt
# hello world
```

### Concurrency

```sh
# fire several requests in parallel; all should complete
for i in 1 2 3 4 5; do
    curl -X POST --data "payload $i" http://localhost/tmp/out$i &
done
wait
cat /tmp/out1 /tmp/out2 /tmp/out3 /tmp/out4 /tmp/out5
```

Each connection is served by its own forked child, so all five POSTs complete without waiting for one another.

## How It Works

```
_start
  ├── socket(AF_INET, SOCK_STREAM, 0)
  ├── bind(sock, 0.0.0.0:80)
  └── listen(sock, 0)
        └── loop:
              ├── wait4(-1, NULL, WNOHANG, NULL)   ; reap finished children
              ├── accept(sock, NULL, NULL)          ; blocking
              ├── fork()
              ├── parent: close(client_fd); goto loop
              └── child:
                    ├── close(listen_fd)
                    ├── read(client_fd, req_buff, 4096)
                    ├── parse method (GET / POST)
                    ├── parse path (null-terminate at space before "HTTP/")
                    ├── GET:  open(path, O_RDONLY) → read → write to client
                    ├── POST: find "\r\n\r\n" → open(path, O_WRONLY|O_CREAT, 0777)
                    │         → write body → close file
                    ├── write(client_fd, "HTTP/1.0 200 OK\r\n\r\n", 19)
                    ├── close(client_fd)
                    └── exit(0)
```

Some points:

- **POST body length** is derived from `read`'s return value minus the offset of the first `\r\n\r\n`. This avoids parsing `Content-Length` entirely, as suggested by the challenge.
- **Zombie reaping** happens at the top of every `accept_loop` iteration via `wait4(-1, NULL, WNOHANG, NULL)`. This is non-blocking and clears children that have exited since the last connection.
- **Register preservation** — syscalls only clobber `rax`, `rcx`, and `r11` on x86-64, so values kept in `r8` (listen fd), `r12` (file fd), `r13` (client fd), `r14` (read count), `r15` (GET bytes-to-write), `rbx` (body start offset), and `rbp` (body length) survive across the handler.

## File Layout

```
.
├── main.s       # the assembly source (GAS, Intel syntax)
├── compile      # build script: as --64 main.s -o main.o && ld main.o -o main
├── main         # compiled binary (output of ./compile, not committed)
└── README.md
```

## Limitations

- **Single `read` for the request.** The server reads at most 4096 bytes in one shot. POST bodies larger than ~4 KiB (headers + body) are truncated.
- **No `Content-Length` / `Connection: close` headers in the response.** Clients rely on EOF (the server's `close`) to know the response is complete. This is valid HTTP/1.0 behavior.
- **No error responses.** If `open` fails, the server still sends `200 OK` (with an empty body for GET or a failed write for POST). It does not emit `404` or `500`.
- **Port 80 is hardcoded.** Change the two bytes at offset 2–3 of the `sockaddr_in` built on the stack to use a different port (remember: network byte order, big-endian).
- **`SIGPIPE` is not ignored.** A client that disconnects mid-response causes its child to die — the parent is unaffected.

## License

Do whatever you want with it.
