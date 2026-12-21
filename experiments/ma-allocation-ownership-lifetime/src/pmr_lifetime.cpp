#include <cstddef>
#include <iostream>
#include <memory_resource>
#include <vector>

namespace {

int checks = 0;
int failures = 0;
int live_artifacts = 0;

void check(bool condition, const char *expression, int line) {
    ++checks;
    if (!condition) {
        ++failures;
        std::cerr << "FAIL line=" << line << ": " << expression << '\n';
    }
}

#define CHECK(expression) check((expression), #expression, __LINE__)

class LoggingResource final : public std::pmr::memory_resource {
public:
    explicit LoggingResource(std::pmr::memory_resource *upstream)
        : upstream_(upstream) {}

    int allocations() const { return allocations_; }
    int deallocations() const { return deallocations_; }

private:
    void *do_allocate(std::size_t bytes, std::size_t alignment) override {
        ++allocations_;
        std::cout << "  upstream allocate #" << allocations_
                  << " bytes=" << bytes << " alignment=" << alignment << '\n';
        return upstream_->allocate(bytes, alignment);
    }

    void do_deallocate(void *p, std::size_t bytes,
                       std::size_t alignment) override {
        ++deallocations_;
        std::cout << "  upstream deallocate #" << deallocations_
                  << " bytes=" << bytes << " alignment=" << alignment << '\n';
        upstream_->deallocate(p, bytes, alignment);
    }

    bool do_is_equal(const std::pmr::memory_resource &other) const noexcept override {
        return this == &other;
    }

    std::pmr::memory_resource *upstream_;
    int allocations_ = 0;
    int deallocations_ = 0;
};

class Artifact {
public:
    explicit Artifact(int id) : id_(id) {
        ++live_artifacts;
        std::cout << "  construct Artifact(" << id_ << ")\n";
    }

    Artifact(Artifact &&other) noexcept : id_(other.id_) {
        ++live_artifacts;
        std::cout << "  move-construct Artifact(" << id_ << ")\n";
    }

    ~Artifact() {
        --live_artifacts;
        std::cout << "  destroy Artifact(" << id_ << ")\n";
    }

    Artifact(const Artifact &) = delete;
    Artifact &operator=(const Artifact &) = delete;
    Artifact &operator=(Artifact &&) = delete;

private:
    int id_;
};

template <typename Resource>
void run_case(const char *name, Resource &resource,
              LoggingResource &upstream) {
    std::cout << "\nCASE " << name << '\n';
    const int allocations_before = upstream.allocations();
    const int deallocations_before = upstream.deallocations();

    {
        std::pmr::vector<Artifact> objects(&resource);
        objects.reserve(3);
        std::cout << "vector: reserve(3), raw storage is ready\n";

        for (int id = 1; id <= 3; ++id) {
            objects.emplace_back(id);
        }
        CHECK(objects.size() == 3);
        CHECK(live_artifacts == 3);

        objects.pop_back();
        CHECK(objects.size() == 2);
        CHECK(live_artifacts == 2);
        std::cout << "pop_back(): Artifact(3) destroyed, raw capacity remains\n";

        objects.clear();
        CHECK(objects.empty());
        CHECK(objects.capacity() == 3);
        CHECK(live_artifacts == 0);
        std::cout << "clear(): elements destroyed, size=0 capacity=3; "
                     "vector still owns raw storage\n";
    }

    CHECK(live_artifacts == 0);
    std::cout << "vector scope ended: no elements remain; its allocator returned "
                 "or released the raw storage according to the resource policy\n";

    resource.release();
    std::cout << "resource.release(): retained storage returned to upstream; "
              << "upstream_allocations=" << upstream.allocations() - allocations_before
              << " upstream_deallocations_total=" << upstream.deallocations() << '\n';
    CHECK(upstream.allocations() > allocations_before);
    CHECK(upstream.deallocations() > deallocations_before);
    CHECK(live_artifacts == 0);
}

}  // namespace

int main() {
    {
        LoggingResource upstream(std::pmr::get_default_resource());
        std::pmr::monotonic_buffer_resource resource(&upstream);
        run_case("monotonic_buffer_resource", resource, upstream);
    }

    {
        LoggingResource upstream(std::pmr::get_default_resource());
        std::pmr::unsynchronized_pool_resource resource(&upstream);
        run_case("unsynchronized_pool_resource", resource, upstream);
    }

    {
        LoggingResource upstream(std::pmr::get_default_resource());
        std::pmr::synchronized_pool_resource resource(&upstream);
        run_case("synchronized_pool_resource", resource, upstream);
    }

    std::cout << "CHECKS pmr assertions=" << checks
              << " failed=" << failures << " live_artifacts=" << live_artifacts
              << '\n';
    return failures == 0 ? 0 : 1;
}
