__attribute__((noreturn)) void custom_entry(void)
{
#if defined(__x86_64__)
    __asm__ volatile(
        "mov $60, %rax\n"
        "xor %rdi, %rdi\n"
        "syscall");
#else
#error "This minimal syscall stub currently supports x86-64 only"
#endif
    __builtin_unreachable();
}
