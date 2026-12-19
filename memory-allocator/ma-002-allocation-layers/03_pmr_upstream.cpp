#include <array>
#include <cstddef>
#include <iostream>
#include <memory_resource>

class tracing_resource final : public std::pmr::memory_resource {
public:
    explicit tracing_resource(std::pmr::memory_resource* upstream)
        : upstream_(upstream) {}

    std::size_t allocate_calls() const noexcept { return allocate_calls_; }
    std::size_t deallocate_calls() const noexcept { return deallocate_calls_; }

private:
    void* do_allocate(std::size_t bytes, std::size_t alignment) override {
        ++allocate_calls_;
        std::cout << "    upstream allocate: bytes=" << bytes
                  << " alignment=" << alignment << '\n';
        return upstream_->allocate(bytes, alignment);
    }

    void do_deallocate(void* memory, std::size_t bytes,
                       std::size_t alignment) override {
        ++deallocate_calls_;
        std::cout << "    upstream deallocate: bytes=" << bytes
                  << " alignment=" << alignment << '\n';
        upstream_->deallocate(memory, bytes, alignment);
    }

    bool do_is_equal(const std::pmr::memory_resource& other) const noexcept override {
        return this == &other;
    }

    std::pmr::memory_resource* upstream_;
    std::size_t allocate_calls_ = 0;
    std::size_t deallocate_calls_ = 0;
};

int main() {
    std::array<std::byte, 1024> local_buffer{};
    tracing_resource root(std::pmr::get_default_resource());
    std::pmr::monotonic_buffer_resource monotonic(
        local_buffer.data(), local_buffer.size(), &root);
    std::pmr::unsynchronized_pool_resource pool(&monotonic);

    constexpr std::size_t bytes = 64;
    constexpr std::size_t alignment = alignof(std::max_align_t);
    std::array<void*, 8> blocks{};

    for (std::size_t i = 0; i < blocks.size(); ++i) {
        blocks[i] = pool.allocate(bytes, alignment);
        std::cout << "pool allocate: slot=" << i + 1
                  << " upstream_allocate_calls=" << root.allocate_calls() << '\n';
    }

    for (void* block : blocks) {
        pool.deallocate(block, bytes, alignment);
    }
    std::cout << "pool deallocate: all eight blocks returned to pool\n";

    void* reused = pool.allocate(bytes, alignment);
    std::cout << "pool allocate after releases: upstream_allocate_calls="
              << root.allocate_calls() << '\n';
    pool.deallocate(reused, bytes, alignment);

    pool.release();
    std::cout << "pool.release: upstream_deallocate_calls="
              << root.deallocate_calls() << '\n';

    monotonic.release();
    std::cout << "monotonic.release: upstream_allocate_calls="
              << root.allocate_calls()
              << " upstream_deallocate_calls=" << root.deallocate_calls() << '\n';
    return 0;
}
