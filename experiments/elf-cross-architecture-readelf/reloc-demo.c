extern int external_value;
extern int external_call(int value);

int initialized_value = 41;
const char message[] = "cross-readelf";

int (*function_pointer)(int) = external_call;

int calculate(int value)
{
    return external_call(value) + external_value
        + initialized_value + message[0];
}
