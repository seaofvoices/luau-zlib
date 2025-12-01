-- Push an element into a max heap
-- @param heap A max heap whose max element is at index 1.
-- @param e The element to be pushed. Assume element "e" is a table
--  and comparison is done via its first entry e[1]
-- @param heap_size current number of elements in the heap.
--  NOTE: There may be some garbage stored in
--  heap[heap_size+1], heap[heap_size+2], etc..
-- @return nil
local function minHeapPush(heap: { { number } }, e: { number }, heap_size: number)
    heap_size = heap_size + 1
    heap[heap_size] = e
    local value = e[1]
    local pos = heap_size
    local parent_pos = (pos - pos % 2) / 2

    while parent_pos >= 1 and heap[parent_pos][1] > value do
        local t = heap[parent_pos]
        heap[parent_pos] = e
        heap[pos] = t
        pos = parent_pos
        parent_pos = (parent_pos - parent_pos % 2) / 2
    end
end

-- Pop an element from a max heap
-- @param heap A max heap whose max element is at index 1.
-- @param heap_size current number of elements in the heap.
-- @return the poped element
-- Note: This function does not change table size of "heap" to save CPU time.
local function minHeapPop(heap: { { number } }, heap_size: number): { number }
    local top = heap[1]
    local e = heap[heap_size]
    local value = e[1]
    heap[1] = e
    heap[heap_size] = top
    heap_size = heap_size - 1

    local pos = 1
    local left_child_pos = pos * 2
    local right_child_pos = left_child_pos + 1

    while left_child_pos <= heap_size do
        local left_child = heap[left_child_pos]
        if right_child_pos <= heap_size and heap[right_child_pos][1] < left_child[1] then
            local right_child = heap[right_child_pos]
            if right_child[1] < value then
                heap[right_child_pos] = e
                heap[pos] = right_child
                pos = right_child_pos
                left_child_pos = pos * 2
                right_child_pos = left_child_pos + 1
            else
                break
            end
        else
            if left_child[1] < value then
                heap[left_child_pos] = e
                heap[pos] = left_child
                pos = left_child_pos
                left_child_pos = pos * 2
                right_child_pos = left_child_pos + 1
            else
                break
            end
        end
    end

    return top
end

return {
    push = minHeapPush,
    pop = minHeapPop,
}
