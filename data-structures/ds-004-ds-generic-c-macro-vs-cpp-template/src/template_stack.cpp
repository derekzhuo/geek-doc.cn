#include "template_stack_impl.hpp"

template class TemplateStack<uint64_t>;

#if STACK_TYPE_COUNT >= 3
template class TemplateStack<uint32_t>;
template class TemplateStack<BigValue>;
#endif
