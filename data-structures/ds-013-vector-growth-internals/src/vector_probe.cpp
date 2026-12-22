// GCC libstdc++ vector layout, growth and relocation probe.
// The layout access is deliberately limited to the protected _M_impl member
// exposed by a derived probe type. It is not a raw object-memory reinterpret cast.

#include <cstddef>
#include <cstdint>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <limits>
#include <memory>
#include <sstream>
#include <stdexcept>
#include <string>
#include <type_traits>
#include <utility>
#include <vector>

#if !defined(__GLIBCXX__)
#error "This probe needs GCC libstdc++ and its _Vector_base::_M_impl declaration."
#endif

namespace {

template <typename T>
struct CountingAllocator {
    using value_type = T;

    inline static std::size_t alloc_calls = 0;
    inline static std::size_t dealloc_calls = 0;
    inline static std::size_t alloc_elements = 0;
    inline static std::size_t dealloc_elements = 0;

    CountingAllocator() noexcept = default;

    template <typename U>
    CountingAllocator(const CountingAllocator<U>&) noexcept {}

    T* allocate(std::size_t n) {
        if (n > max_size()) {
            throw std::bad_array_new_length();
        }
        ++alloc_calls;
        alloc_elements += n;
        return static_cast<T*>(::operator new(n * sizeof(T)));
    }

    void deallocate(T* p, std::size_t n) noexcept {
        ++dealloc_calls;
        dealloc_elements += n;
        ::operator delete(p);
    }

    std::size_t max_size() const noexcept {
        return std::numeric_limits<std::size_t>::max() / sizeof(T);
    }

    template <typename U>
    bool operator==(const CountingAllocator<U>&) const noexcept {
        return true;
    }

    template <typename U>
    bool operator!=(const CountingAllocator<U>&) const noexcept {
        return false;
    }

    static void reset() {
        alloc_calls = 0;
        dealloc_calls = 0;
        alloc_elements = 0;
        dealloc_elements = 0;
    }
};

template <typename T, typename Alloc = std::allocator<T>>
class ProbeVector : public std::vector<T, Alloc> {
public:
    using Base = std::vector<T, Alloc>;
    using Base::Base;

    struct Layout {
        const T* start{};
        const T* finish{};
        const T* end_of_storage{};
    };

    Layout layout() const noexcept {
        return {
            this->_M_impl._M_start,
            this->_M_impl._M_finish,
            this->_M_impl._M_end_of_storage,
        };
    }

    bool layout_ok() const noexcept {
        const Layout p = layout();
        if (p.start == nullptr) {
            return p.finish == nullptr && p.end_of_storage == nullptr &&
                   this->size() == 0 && this->capacity() == 0;
        }
        return p.finish == p.start + this->size() &&
               p.end_of_storage == p.start + this->capacity() &&
               this->data() == p.start;
    }
};

std::string pointer_string(const void* p) {
    if (p == nullptr) {
        return "0x0";
    }
    std::ostringstream out;
    out << p;
    return out.str();
}

void require(bool condition, const std::string& message) {
    if (!condition) {
        throw std::runtime_error(message);
    }
}

using IntAlloc = CountingAllocator<int>;
using IntVector = ProbeVector<int, IntAlloc>;

void int_growth(const std::string& csv_path) {
    std::ofstream csv(csv_path);
    require(csv.good(), "cannot open CSV output: " + csv_path);

    csv << "round,step,value,size,capacity,old_size,old_capacity,"
           "allocation_calls,deallocation_calls,relocated_elements,"
           "start,finish,end_of_storage,layout_ok\n";

    for (int round = 1; round <= 5; ++round) {
        IntAlloc::reset();
        std::size_t growth_after_first = 0;
        std::size_t relocated_total = 0;

        {
            IntVector values;
            for (int step = 1; step <= 40; ++step) {
                const std::size_t old_size = values.size();
                const std::size_t old_capacity = values.capacity();
                const auto before = values.layout();
                (void)before;
                const std::size_t allocs_before = IntAlloc::alloc_calls;
                const std::size_t deallocs_before = IntAlloc::dealloc_calls;

                values.emplace_back(step - 1);

                const auto after = values.layout();
                const bool capacity_grew = old_capacity != values.capacity();
                const std::size_t alloc_delta =
                    IntAlloc::alloc_calls - allocs_before;
                const std::size_t dealloc_delta =
                    IntAlloc::dealloc_calls - deallocs_before;
                const std::size_t relocated =
                    capacity_grew ? old_size : 0;

                if (capacity_grew && step > 1) {
                    ++growth_after_first;
                }
                relocated_total += relocated;

                require(values.layout_ok(), "broken three-pointer invariant");
                require(values.back() == step - 1, "wrong pushed value");
                if (capacity_grew) {
                    require(alloc_delta == 1, "growth did not allocate exactly once");
                    if (step == 1) {
                        require(dealloc_delta == 0, "first allocation freed something");
                    } else {
                        require(dealloc_delta == 1, "growth did not free old buffer once");
                    }
                } else {
                    require(alloc_delta == 0, "non-growth push allocated");
                    require(dealloc_delta == 0, "non-growth push deallocated");
                }

                csv << round << ',' << step << ',' << step - 1 << ','
                    << values.size() << ',' << values.capacity() << ','
                    << old_size << ',' << old_capacity << ','
                    << alloc_delta << ',' << dealloc_delta << ','
                    << relocated << ','
                    << pointer_string(after.start) << ','
                    << pointer_string(after.finish) << ','
                    << pointer_string(after.end_of_storage) << ','
                    << (values.layout_ok() ? 1 : 0) << '\n';
            }

            for (std::size_t i = 0; i < values.size(); ++i) {
                require(values[i] == static_cast<int>(i), "value mismatch after pushes");
            }

            std::cout << "INT_ROUND round=" << round
                      << " pushes=40 final_size=" << values.size()
                      << " final_capacity=" << values.capacity()
                      << " alloc_calls=" << IntAlloc::alloc_calls
                      << " dealloc_calls_before_destruction=" << IntAlloc::dealloc_calls
                      << " growth_after_first=" << growth_after_first
                      << " relocated_total=" << relocated_total
                      << " sizeof_vector=" << sizeof(IntVector)
                      << " layout_checks=40 value_checks=40\n";
        }

        std::cout << "INT_DESTRUCTOR round=" << round
                  << " alloc_calls=" << IntAlloc::alloc_calls
                  << " dealloc_calls=" << IntAlloc::dealloc_calls << '\n';
        require(IntAlloc::alloc_calls == IntAlloc::dealloc_calls,
                "vector buffers were not balanced");
    }

    csv.close();
    require(csv.good(), "failed while writing CSV: " + csv_path);
}

template <bool NoThrowMove>
struct ResourceValue {
    inline static std::size_t constructions = 0;
    inline static std::size_t copy_attempts = 0;
    inline static std::size_t copy_completed = 0;
    inline static std::size_t move_attempts = 0;
    inline static std::size_t move_completed = 0;
    inline static std::size_t destructions = 0;
    inline static std::size_t copy_fail_at = 0;
    inline static std::size_t move_fail_at = 0;

    int id;
    std::unique_ptr<int> resource;

    explicit ResourceValue(int value)
        : id(value), resource(std::make_unique<int>(value)) {
        ++constructions;
    }

    ResourceValue(const ResourceValue& other) : id(other.id) {
        ++copy_attempts;
        if (copy_fail_at != 0 && copy_attempts == copy_fail_at) {
            throw std::runtime_error("injected copy-constructor failure");
        }
        if (other.resource) {
            resource = std::make_unique<int>(*other.resource);
        }
        ++copy_completed;
    }

    ResourceValue(ResourceValue&& other) noexcept(NoThrowMove) : id(other.id) {
        ++move_attempts;
        if constexpr (!NoThrowMove) {
            if (move_fail_at != 0 && move_attempts == move_fail_at) {
                throw std::runtime_error("injected move-constructor failure");
            }
        }
        resource = std::move(other.resource);
        ++move_completed;
    }

    ~ResourceValue() {
        ++destructions;
    }

    ResourceValue& operator=(const ResourceValue&) = delete;
    ResourceValue& operator=(ResourceValue&&) = delete;

    bool resource_ok() const {
        return resource && *resource == id;
    }

    static void reset_counters() {
        constructions = 0;
        copy_attempts = 0;
        copy_completed = 0;
        move_attempts = 0;
        move_completed = 0;
        destructions = 0;
        copy_fail_at = 0;
        move_fail_at = 0;
    }
};

struct MoveOnlyValue {
    inline static std::size_t constructions = 0;
    inline static std::size_t move_attempts = 0;
    inline static std::size_t move_completed = 0;
    inline static std::size_t destructions = 0;
    inline static std::size_t move_fail_at = 0;

    int id;
    std::unique_ptr<int> resource;

    explicit MoveOnlyValue(int value)
        : id(value), resource(std::make_unique<int>(value)) {
        ++constructions;
    }

    MoveOnlyValue(const MoveOnlyValue&) = delete;
    MoveOnlyValue& operator=(const MoveOnlyValue&) = delete;

    MoveOnlyValue(MoveOnlyValue&& other) noexcept(false) : id(other.id) {
        ++move_attempts;
        if (move_fail_at != 0 && move_attempts == move_fail_at) {
            throw std::runtime_error("injected move-only failure");
        }
        resource = std::move(other.resource);
        ++move_completed;
    }

    MoveOnlyValue& operator=(MoveOnlyValue&&) = delete;

    ~MoveOnlyValue() {
        ++destructions;
    }

    static void reset_counters() {
        constructions = 0;
        move_attempts = 0;
        move_completed = 0;
        destructions = 0;
        move_fail_at = 0;
    }
};

using FastValue = ResourceValue<true>;
using CopyFallbackValue = ResourceValue<false>;

template <typename Value>
using ResourceVector =
    ProbeVector<Value, CountingAllocator<Value>>;

template <typename Value>
void verify_resources(const ResourceVector<Value>& values) {
    for (std::size_t i = 0; i < values.size(); ++i) {
        require(values[i].id == static_cast<int>(i), "resource id mismatch");
        require(values[i].resource_ok(), "resource content mismatch");
    }
}

template <typename Value>
void value_round(int round, const std::string& label) {
    using Alloc = CountingAllocator<Value>;
    Value::reset_counters();
    Alloc::reset();
    std::size_t copied_total = 0;
    std::size_t moved_total = 0;

    {
        ResourceVector<Value> values;
        for (int step = 1; step <= 10; ++step) {
            const std::size_t old_size = values.size();
            const std::size_t old_capacity = values.capacity();
            const std::size_t copies_before = Value::copy_attempts;
            const std::size_t moves_before = Value::move_attempts;
            const std::size_t destructions_before = Value::destructions;

            values.emplace_back(step - 1);

            const bool grew = old_capacity != values.capacity();
            const std::size_t copies = Value::copy_attempts - copies_before;
            const std::size_t moves = Value::move_attempts - moves_before;
            const std::size_t destroyed =
                Value::destructions - destructions_before;

            if (grew && step > 1) {
                require(copies + moves == old_size,
                        "relocation did not account for every old element");
                copied_total += copies;
                moved_total += moves;
                std::cout << "VALUE_GROWTH type=" << label
                          << " round=" << round << " push=" << step
                          << " old_size=" << old_size
                          << " old_capacity=" << old_capacity
                          << " new_capacity=" << values.capacity()
                          << " copy_attempts=" << copies
                          << " move_attempts=" << moves
                          << " old_destructions=" << destroyed << '\n';
            } else if (!grew) {
                require(copies == 0 && moves == 0,
                        "ordinary push unexpectedly relocated elements");
            }

            require(values.layout_ok(), "resource vector layout invariant failed");
        }
        verify_resources(values);

        std::cout << "VALUE_SUMMARY type=" << label << " round=" << round
                  << " size=" << values.size()
                  << " capacity=" << values.capacity()
                  << " copy_attempts_total=" << Value::copy_attempts
                  << " copy_completed_total=" << Value::copy_completed
                  << " move_attempts_total=" << Value::move_attempts
                  << " move_completed_total=" << Value::move_completed
                  << " growth_copies=" << copied_total
                  << " growth_moves=" << moved_total
                  << " destructions_before_destruction=" << Value::destructions
                  << " alloc_calls=" << Alloc::alloc_calls
                  << " dealloc_calls=" << Alloc::dealloc_calls << '\n';
    }

    std::cout << "VALUE_DESTRUCTOR type=" << label << " round=" << round
              << " destructions=" << Value::destructions
              << " alloc_calls=" << Alloc::alloc_calls
              << " dealloc_calls=" << Alloc::dealloc_calls << '\n';
    require(Alloc::alloc_calls == Alloc::dealloc_calls,
            "resource vector buffers were not balanced");
}

void value_modes() {
    using FastSelected = decltype(std::move_if_noexcept(std::declval<FastValue&>()));
    using CopySelected = decltype(std::move_if_noexcept(std::declval<CopyFallbackValue&>()));

    std::cout << "TRAIT type=nothrow_resource"
              << " nothrow_move=" << std::is_nothrow_move_constructible_v<FastValue>
              << " copy_constructible=" << std::is_copy_constructible_v<FastValue>
              << " move_if_noexcept="
              << (std::is_rvalue_reference_v<FastSelected> ? "rvalue" : "const_lvalue")
              << " sizeof=" << sizeof(FastValue) << '\n';
    std::cout << "TRAIT type=throwing_move_copyable"
              << " nothrow_move=" << std::is_nothrow_move_constructible_v<CopyFallbackValue>
              << " copy_constructible=" << std::is_copy_constructible_v<CopyFallbackValue>
              << " move_if_noexcept="
              << (std::is_rvalue_reference_v<CopySelected> ? "rvalue" : "const_lvalue")
              << " sizeof=" << sizeof(CopyFallbackValue) << '\n';
    std::cout << "TRAIT type=throwing_move_only"
              << " nothrow_move=" << std::is_nothrow_move_constructible_v<MoveOnlyValue>
              << " copy_constructible=" << std::is_copy_constructible_v<MoveOnlyValue>
              << " sizeof=" << sizeof(MoveOnlyValue) << '\n';

    for (int round = 1; round <= 5; ++round) {
        value_round<FastValue>(round, "nothrow_resource");
        value_round<CopyFallbackValue>(round, "throwing_move_copyable");
    }
}

void layout_mode() {
    ProbeVector<int> values;
    std::cout << "SIZE std_vector_int=" << sizeof(std::vector<int>)
              << " probe_vector_int=" << sizeof(values) << '\n';

    auto print_state = [&](const std::string& label) {
        const auto p = values.layout();
        std::cout << "LAYOUT " << label
                  << " size=" << values.size()
                  << " capacity=" << values.capacity()
                  << " start=" << pointer_string(p.start)
                  << " finish=" << pointer_string(p.finish)
                  << " end_of_storage=" << pointer_string(p.end_of_storage)
                  << " layout_ok=" << values.layout_ok() << '\n';
    };

    print_state("empty");
    values.reserve(8);
    require(values.size() == 0 && values.capacity() == 8, "reserve changed size");
    print_state("reserve_8");

    for (int i = 0; i < 8; ++i) {
        values.emplace_back(i);
    }
    require(values.size() == 8 && values.capacity() == 8, "fill reserved range");
    print_state("push_8");

    for (int i = 0; i < 8; ++i) {
        values.pop_back();
    }
    require(values.size() == 0 && values.capacity() == 8, "pop changed capacity");
    print_state("pop_all");

    for (int i = 10; i < 14; ++i) {
        values.emplace_back(i);
    }
    require(values.size() == 4 && values.capacity() == 8, "reuse capacity");
    print_state("reuse_after_pop");

    values.clear();
    require(values.size() == 0 && values.capacity() == 8, "clear changed capacity");
    print_state("clear");

    ProbeVector<int> bulk;
    bulk.reserve(4);
    bulk.emplace_back(1);
    bulk.emplace_back(2);
    std::cout << "BULK_INSERT before_size=" << bulk.size()
              << " before_capacity=" << bulk.capacity()
              << " add=3\n";
    bulk.insert(bulk.cend(), std::size_t{3}, 9);
    std::cout << "BULK_INSERT after_size=" << bulk.size()
              << " after_capacity=" << bulk.capacity() << '\n';
    require(bulk.size() == 5, "bulk insert size");
    require(bulk[0] == 1 && bulk[1] == 2 && bulk[2] == 9 &&
            bulk[3] == 9 && bulk[4] == 9, "bulk insert values");
    require(bulk.layout_ok(), "bulk insert layout");
}

void exception_mode() {
    using CopyVector = ResourceVector<CopyFallbackValue>;
    using CopyAlloc = CountingAllocator<CopyFallbackValue>;

    CopyFallbackValue::reset_counters();
    CopyAlloc::reset();

    {
        CopyVector values;
        for (int i = 0; i < 4; ++i) {
            values.emplace_back(i);
        }
        require(values.size() == 4 && values.capacity() == 4, "copy setup");
        const auto before = values.layout();
        const std::size_t allocs_before = CopyAlloc::alloc_calls;
        const std::size_t deallocs_before = CopyAlloc::dealloc_calls;
        CopyFallbackValue::copy_fail_at =
            CopyFallbackValue::copy_attempts + 2;

        bool caught = false;
        try {
            values.emplace_back(44);
        } catch (const std::runtime_error& error) {
            caught = true;
            std::cout << "COPY_EXCEPTION caught=1 what=\"" << error.what() << "\"\n";
        }
        require(caught, "injected copy failure did not throw");
        CopyFallbackValue::copy_fail_at = 0;

        const auto after = values.layout();
        const bool same_buffer = before.start == after.start &&
                                  before.finish == after.finish &&
                                  before.end_of_storage == after.end_of_storage;
        require(values.size() == 4 && values.capacity() == 4,
                "copy exception changed size or capacity");
        require(same_buffer, "copy exception changed the original buffer pointers");
        verify_resources(values);

        std::cout << "COPY_AFTER_THROW size=" << values.size()
                  << " capacity=" << values.capacity()
                  << " same_three_pointers=" << same_buffer
                  << " originals_resource_ok=1"
                  << " alloc_delta=" << CopyAlloc::alloc_calls - allocs_before
                  << " dealloc_delta=" << CopyAlloc::dealloc_calls - deallocs_before
                  << " copy_attempts_total=" << CopyFallbackValue::copy_attempts
                  << " copy_completed_total=" << CopyFallbackValue::copy_completed
                  << '\n';

        values.emplace_back(4);
        require(values.size() == 5 && values.capacity() == 8, "copy retry growth");
        for (std::size_t i = 0; i < values.size(); ++i) {
            require(values[i].id == static_cast<int>(i), "retry id mismatch");
            require(values[i].resource_ok(), "retry resource mismatch");
        }
        std::cout << "COPY_RETRY size=" << values.size()
                  << " capacity=" << values.capacity()
                  << " ids_and_resources_ok=1\n";
    }

    using MoveVector = ResourceVector<MoveOnlyValue>;
    using MoveAlloc = CountingAllocator<MoveOnlyValue>;

    MoveOnlyValue::reset_counters();
    MoveAlloc::reset();

    {
        MoveVector values;
        for (int i = 0; i < 4; ++i) {
            values.emplace_back(i);
        }
        require(values.size() == 4 && values.capacity() == 4, "move setup");
        const auto before = values.layout();
        MoveOnlyValue::move_fail_at = MoveOnlyValue::move_attempts + 2;

        bool caught = false;
        try {
            values.emplace_back(44);
        } catch (const std::runtime_error& error) {
            caught = true;
            std::cout << "MOVE_EXCEPTION caught=1 what=\"" << error.what() << "\"\n";
        }
        require(caught, "injected move failure did not throw");
        MoveOnlyValue::move_fail_at = 0;

        const auto after = values.layout();
        const bool same_buffer = before.start == after.start &&
                                  before.finish == after.finish &&
                                  before.end_of_storage == after.end_of_storage;
        std::size_t null_resources = 0;
        for (std::size_t i = 0; i < values.size(); ++i) {
            if (!values[i].resource) {
                ++null_resources;
            }
            std::cout << "MOVE_ELEMENT_STATE index=" << i
                      << " id=" << values[i].id
                      << " has_resource=" << (values[i].resource ? 1 : 0) << '\n';
        }

        std::cout << "MOVE_AFTER_THROW size=" << values.size()
                  << " capacity=" << values.capacity()
                  << " same_three_pointers=" << same_buffer
                  << " null_resources=" << null_resources
                  << " move_attempts_total=" << MoveOnlyValue::move_attempts
                  << " move_completed_total=" << MoveOnlyValue::move_completed
                  << '\n';
        require(values.size() == 4 && values.capacity() == 4,
                "move exception changed size or capacity");
        require(same_buffer, "move exception changed buffer pointers");
        require(null_resources == 1, "unexpected moved-from element count");
    }
}

}  // namespace

int main(int argc, char** argv) {
    std::cout << "PROBE_BUILD cplusplus=" << __cplusplus
              << " glibcxx=" << __GLIBCXX__
              << " compiler=" <<
#if defined(__clang__)
        "clang"
#elif defined(__GNUC__)
        "gcc"
#else
        "unknown"
#endif
              << '\n';

    if (argc < 2) {
        std::cerr << "usage: vector_probe int <csv> | layout | values | exceptions\n";
        return 2;
    }

    const std::string mode = argv[1];
    try {
        if (mode == "int") {
            require(argc == 3, "int mode requires a CSV path");
            int_growth(argv[2]);
        } else if (mode == "layout") {
            layout_mode();
        } else if (mode == "values") {
            value_modes();
        } else if (mode == "exceptions") {
            exception_mode();
        } else {
            std::cerr << "unknown mode: " << mode << '\n';
            return 2;
        }
    } catch (const std::exception& error) {
        std::cerr << "PROBE_ERROR mode=" << mode << " what=\""
                  << error.what() << "\"\n";
        return 1;
    }

    std::cout << "PROBE_OK mode=" << mode << '\n';
    return 0;
}
