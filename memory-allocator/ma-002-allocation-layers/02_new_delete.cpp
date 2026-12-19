#include <iostream>

class Widget final {
public:
    explicit Widget(int value) : value_(value) {
        std::cout << "  constructor: value=" << value_ << '\n';
    }

    ~Widget() {
        std::cout << "  destructor: value=" << value_ << '\n';
    }

private:
    int value_;
};

int main() {
    std::cout << "new Widget(7):\n";
    Widget* widget = new Widget(7);

    std::cout << "delete widget:\n";
    delete widget;
    widget = nullptr;
    return 0;
}
