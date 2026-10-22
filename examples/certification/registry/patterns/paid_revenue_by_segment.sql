SELECT customers.segment,
       sum(orders.amount) AS revenue,
       count(*) AS orders
FROM orders
JOIN customers ON orders.customer_id = customers.customer_id
WHERE orders.status = 'paid'
GROUP BY customers.segment
