#include <iostream>
#include <memory>
#include <utility>

namespace {

int checks = 0;
int failures = 0;

void check(bool condition, const char *expression, int line) {
    ++checks;
    if (!condition) {
        ++failures;
        std::cerr << "FAIL line=" << line << ": " << expression << '\n';
    }
}

#define CHECK(expression) check((expression), #expression, __LINE__)

class Artifact {
public:
    explicit Artifact(int id) : id_(id) {
        std::cout << "  construct Artifact(" << id_ << ")\n";
    }

    ~Artifact() {
        std::cout << "  destroy Artifact(" << id_ << ")\n";
    }

    Artifact(const Artifact &) = delete;
    Artifact &operator=(const Artifact &) = delete;

    int id() const { return id_; }

private:
    int id_;
};

std::unique_ptr<Artifact> create_artifact(int id) {
    return std::make_unique<Artifact>(id);
}

/* Taking the parameter by value means this function owns the object. */
void consume_artifact(std::unique_ptr<Artifact> owner) {
    CHECK(owner != nullptr);
    std::cout << "  consume Artifact(" << owner->id() << ")\n";
}

}  // namespace

int main() {
    auto first = create_artifact(1);
    CHECK(first != nullptr);

    Artifact *observer = first.get();
    CHECK(observer != nullptr);
    std::cout << "first owns Artifact(" << first->id()
              << "); get() creates a non-owning observer\n";

    auto second = std::move(first);
    CHECK(first == nullptr);
    CHECK(second != nullptr);
    CHECK(second.get() == observer);
    std::cout << "after move: first is empty, second owns the same object\n";

    consume_artifact(std::move(second));
    CHECK(second == nullptr);
    std::cout << "after consume_artifact returns: the moved-to parameter destroyed the object\n";

    auto third = create_artifact(3);
    third.reset();
    CHECK(third == nullptr);
    std::cout << "reset(): destroyed the object and ended ownership\n";

    auto fourth = create_artifact(4);
    Artifact *raw = fourth.release();
    CHECK(fourth == nullptr);
    CHECK(raw != nullptr);
    std::cout << "release(): unique_ptr gives up ownership; raw still needs delete\n";
    delete raw;
    raw = nullptr;

    std::cout << "CHECKS unique_ptr assertions=" << checks
              << " failed=" << failures << '\n';
    return failures == 0 ? 0 : 1;
}
