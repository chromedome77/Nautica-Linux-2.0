#include "Desk.h"
#include <algorithm>
#include <cerrno>
#include <chrono>
#include <fcntl.h>
#include <poll.h>
#include <spawn.h>
#include <sys/pidfd.h>
#include <sys/wait.h>
#include <unistd.h>

namespace {
struct File {
    int fd;
    void close() { if (fd >= 0) ::close(fd); fd = -1; }
    ~File() { close(); }
};

int reap(pid_t child, int &status, int flags) {
    int result;
    do result = waitpid(child, &status, flags); while (result < 0 && errno == EINTR);
    return result;
}

int stop(pid_t child, int reason) {
    // Only stop our Storebrowse command. A session it launched may still be in use.
    int status;
    kill(child, SIGTERM);
    for (int i = 0; i < 10; ++i) {
        if (reap(child, status, WNOHANG) != 0) return reason;
        poll(nullptr, 0, 10);
    }
    kill(child, SIGKILL);
    reap(child, status, 0);
    return reason;
}
}

int desk_run(char *const argv[], char *const env[], int timeout_ms, bool (*cancelled)(),
             void (*append)(void *, const uint8_t *, size_t), void *context) {
    using namespace std::chrono;
    if (cancelled()) return DeskCancelled;
    int pipefd[2];
    if (pipe2(pipefd, O_CLOEXEC)) return DeskRead;
    File reader{pipefd[0]}, writer{pipefd[1]};
    if (fcntl(reader.fd, F_SETFL, O_NONBLOCK) < 0) return DeskRead;

    pid_t child;
    posix_spawn_file_actions_t actions;
    if (posix_spawn_file_actions_init(&actions)) return DeskSpawn;
    const bool failed =
        posix_spawn_file_actions_adddup2(&actions, writer.fd, STDOUT_FILENO) ||
        posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0) ||
        posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0) ||
        posix_spawn_file_actions_addclosefrom_np(&actions, 3) ||
        posix_spawn(&child, argv[0], &actions, nullptr, argv, env);
    posix_spawn_file_actions_destroy(&actions);
    if (failed) return DeskSpawn;
    writer.close();

    const auto deadline = steady_clock::now() + milliseconds(timeout_ms);
    File process{pidfd_open(child, 0)}; // poll ignores -1 on older kernels
    uint8_t buffer[16384];
    size_t total = 0;
    int status = 0;
    bool exited = false;
    for (;;) {
        if (!exited) {
            int result = reap(child, status, WNOHANG);
            if (result < 0) return DeskRead;
            exited = result != 0;
        }
        const auto remaining = ceil<milliseconds>(deadline - steady_clock::now()).count();
        if (cancelled() || remaining <= 0) {
            int reason = remaining <= 0 ? DeskTimeout : DeskCancelled;
            return exited ? reason : stop(child, reason);
        }
        if (reader.fd >= 0) {
            ssize_t count = read(reader.fd, buffer, sizeof buffer);
            if (count > 0) {
                total += count;
                if (total > 16 * 1024 * 1024) return exited ? DeskTooLarge : stop(child, DeskTooLarge);
                append(context, buffer, count);
                continue;
            }
            if (count == 0) reader.close();
            else if (errno == EINTR) continue;
            else if (errno != EAGAIN) return exited ? DeskRead : stop(child, DeskRead);
        }
        // Drain already buffered bytes on exit, without waiting for a helper that inherited stdout.
        if (exited) return WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
        pollfd events[] = {{reader.fd, POLLIN, 0}, {process.fd, POLLIN, 0}};
        if (poll(events, 2, std::min<long>(40, remaining)) < 0 && errno != EINTR)
            return stop(child, DeskRead);
    }
}
