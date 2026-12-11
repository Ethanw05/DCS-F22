// GPL-3.0-or-later. One low-priority background thread for the stored
// ground-map picture: a small bounded FIFO of jobs, created lazily, joined by
// stop(). The posting (game) thread never waits for a job.
#pragma once
#include <Windows.h>
#include <condition_variable>
#include <cstddef>
#include <deque>
#include <functional>
#include <mutex>
#include <thread>
#include <utility>

namespace SarWorker {
class Worker {
public:
    static constexpr std::size_t capacity = 8;
    Worker() = default;
    Worker(const Worker&) = delete;
    Worker& operator=(const Worker&) = delete;
    ~Worker() { stop(); }
    // False when the queue is full or the thread could not be created; the
    // caller keeps the job and retries on a later update.
    bool post(std::function<void()> job) {
        std::unique_lock<std::mutex> lock(mutex_);
        if (queue_.size() >= capacity) return false;
        if (!thread_.joinable()) {
            quit_ = false;
            try { thread_ = std::thread([this] { run(); }); } catch (...) { return false; }
        }
        queue_.push_back(std::move(job));
        lock.unlock();
        wake_.notify_one();
        return true;
    }
    // No job queued or running.
    bool idle() const {
        std::lock_guard<std::mutex> lock(mutex_);
        return queue_.empty() && !running_;
    }
    // Drops queued jobs, waits for the running one and joins the thread. The
    // running job must observe its own cancel flag (set it before calling).
    void stop() {
        std::thread joined;
        {
            std::lock_guard<std::mutex> lock(mutex_);
            queue_.clear(); quit_ = true;
            joined = std::move(thread_);
        }
        wake_.notify_all();
        if (joined.joinable()) joined.join();
    }
    // Drops queued jobs without stopping the thread.
    void discard() {
        std::lock_guard<std::mutex> lock(mutex_);
        queue_.clear();
    }
private:
    void run() {
        SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL);
        for (;;) {
            std::function<void()> job;
            {
                std::unique_lock<std::mutex> lock(mutex_);
                wake_.wait(lock, [this] { return quit_ || !queue_.empty(); });
                if (quit_) return;
                job = std::move(queue_.front()); queue_.pop_front();
                running_ = true;
            }
            try { job(); } catch (...) {} // A job reports failure through its own state.
            job = nullptr;
            std::lock_guard<std::mutex> lock(mutex_);
            running_ = false;
        }
    }
    mutable std::mutex mutex_;
    std::condition_variable wake_;
    std::deque<std::function<void()>> queue_;
    std::thread thread_;
    bool quit_{}, running_{};
};
}
