.intel_syntax noprefix
.global _start

.section .bss
        req_buff: .skip 4096
        reply: .skip 4096

.section .data
        msg: .asciz "HTTP/1.0 200 OK\r\n\r\n"

.section .text
_start:
        # socket
        mov rdi, 0x02
        mov rsi, 0x01
        mov rdx, 0x00
        mov rax, 0x29
        syscall
        mov r8, rax                     # listen fd

        # bind
        mov rdi, r8
        mov rdx, 16
        sub rsp, 16
        mov BYTE PTR [rsp], 0x02
        add rsp, 1
        mov BYTE PTR [rsp], 0x00
        add rsp, 1
        mov BYTE PTR [rsp], 0x00
        add rsp, 1
        mov BYTE PTR [rsp], 0x50
        add rsp, 1
        mov BYTE PTR [rsp], 0x00
        add rsp, 1
        mov BYTE PTR [rsp], 0x00
        add rsp, 1
        mov BYTE PTR [rsp], 0x00
        add rsp, 1
        mov BYTE PTR [rsp], 0x00
        add rsp, 1
        mov BYTE PTR [rsp], 0x00
        add rsp, 1
        mov BYTE PTR [rsp], 0x00
        add rsp, 1
        mov BYTE PTR [rsp], 0x00
        add rsp, 1
        mov BYTE PTR [rsp], 0x00
        add rsp, 1
        mov BYTE PTR [rsp], 0x00
        add rsp, 1
        mov BYTE PTR [rsp], 0x00
        add rsp, 1
        mov BYTE PTR [rsp], 0x00
        add rsp, 1
        mov BYTE PTR [rsp], 0x00
        add rsp, 1
        sub rsp, 16
        mov rsi, rsp
        mov eax, 0x31
        syscall

        # listen
        mov rsi, 0x00
        mov rax, 0x32
        syscall

accept_loop:
        # reap zombies non-blocking
        mov rdi, -1
        mov rsi, 0
        mov rdx, 1
        mov r10, 0
        mov rax, 61
        syscall

        # accept
        mov rdi, r8
        mov rsi, 0x00
        mov rdx, 0x00
        mov rax, 0x2b
        syscall
        mov r13, rax                    # client fd

        # fork: parent loops, child handles
        mov rax, 57
        syscall
        test rax, rax
        jz  child
        mov rdi, r13
        mov rax, 0x03
        syscall
        jmp accept_loop

child:
        # close listen fd
        mov rdi, r8
        mov rax, 0x03
        syscall

        # read request
        mov rdi, r13
        lea rsi, [rip + req_buff]
        mov rdx, 4096
        mov rax, 0
        syscall
        mov r14, rax                    # r14 = total bytes read

        # method detection
        lea rsi, [rip + req_buff]
        cmp BYTE PTR [rsi], 0x50        # 'P' = POST
        je  post_entry
        add rsi, 4                      # GET: path at req_buff + 4
        jmp parse_path
post_entry:
        add rsi, 5                      # POST: path at req_buff + 5

parse_path:
        cmp BYTE PTR [rsi], 0x20        # space before HTTP
        je  path_end
        cmp BYTE PTR [rsi], 0x00
        je  path_end
        inc rsi
        jmp parse_path

path_end:
        mov BYTE PTR [rsi], 0x00        # null-terminate path

        # branch on method (again)
        lea rdi, [rip + req_buff]
        cmp BYTE PTR [rdi], 0x50
        je  do_post

        # ====== GET ======
        add rdi, 4
        mov rsi, 0x00
        mov rax, 2
        syscall
        mov r12, rax

        mov rdi, r12
        lea rsi, [rip + reply]
        mov rdx, 4096
        mov rax, 0
        syscall
        mov r15, rax

        mov rdi, r12
        mov rax, 0x03
        syscall

        lea rsi, [rip + msg]
        mov rdi, r13
        mov rdx, 19
        mov rax, 1
        syscall

        lea rsi, [rip + reply]
        mov rdi, r13
        mov rdx, r15
        mov rax, 1
        syscall
        jmp child_exit

        # ====== POST ======
do_post:
        # find \r\n\r\n (end of headers)
        lea rsi, [rip + req_buff]
find_hdr_end:
        cmp BYTE PTR [rsi], 0x0d
        jne  fhe_next
        cmp BYTE PTR [rsi+1], 0x0a
        jne  fhe_next
        cmp BYTE PTR [rsi+2], 0x0d
        jne  fhe_next
        cmp BYTE PTR [rsi+3], 0x0a
        je   hdr_end_found
fhe_next:
        inc rsi
        jmp find_hdr_end

hdr_end_found:
        add rsi, 4                      # skip \r\n\r\n
        lea rax, [rip + req_buff]
        sub rsi, rax                    # body_start offset
        mov rbx, rsi                    # rbx = body_start

        # body length = total_read - body_start
        mov rbp, r14
        sub rbp, rbx                    # rbp = body length

        # open file for writing
        lea rdi, [rip + req_buff]
        add rdi, 5
        mov rsi, 0x41                   # O_WRONLY | O_CREAT
        mov rdx, 0x1ff                  # 0777
        mov rax, 2
        syscall
        mov r12, rax

        # write body
        mov rdi, r12
        lea rsi, [rip + req_buff]
        add rsi, rbx
        mov rdx, rbp
        mov rax, 1
        syscall

        # close file
        mov rdi, r12
        mov rax, 0x03
        syscall

        # send 200 OK
        lea rsi, [rip + msg]
        mov rdi, r13
        mov rdx, 19
        mov rax, 1
        syscall

child_exit:
        # close client and exit
        mov rdi, r13
        mov rax, 0x03
        syscall
        mov rdi, 0
        mov rax, 0x3c
        syscall
